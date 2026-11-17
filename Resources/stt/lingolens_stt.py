#!/usr/bin/env python3
"""LingoLens 本地语音转写边车（Whisper / Qwen3-ASR，mlx-audio）。

协议
----
  启动   python3 lingolens_stt.py --model <dir> [--language auto] [--hotwords a,b]
  输入   stdin 上持续写入 **16 kHz 单声道 int16 小端 PCM**（纯流，无分帧）
  输出   stdout 按行输出 JSON；stderr 只放日志，避免污染协议
  结束   stdin EOF → 转写掉最后一段后退出

输出事件
--------
  {"type":"ready"}
  {"type":"final","text":str,"start":float,"end":float,"elapsed":float,"language":str|null}
  {"type":"error","message":str}

人声检测负责实时断句，只有听到语音才调用转写模型。Qwen3-ASR 和 Whisper
在自动模式下各自识别语种；不会把中英文模型的两份文本拼接到一起。
"""
import argparse
import json
import os
import queue
import re
import sys
import threading
import time

import numpy as np

from speech_segmenter import EnergyVAD, Segmenter, SileroVAD

INT16_SCALE = 32768.0

# 已知的 Whisper 幻觉片段：几乎只在静音/噪声上出现，命中就整段丢弃。
HALLUCINATION_MARKERS = (
    "请不吝点赞",
    "订阅转发",
    "字幕志愿者",
    "明镜与点点",
    "打赏支持",
    "字幕由",
)
# Qwen3-ASR 用语言名，Whisper 用语言代码。两者用 None 开启自动识别。
QWEN3_LANGUAGES = {
    "zh": "Chinese", "en": "English", "yue": "Cantonese", "ar": "Arabic",
    "de": "German", "fr": "French", "es": "Spanish", "pt": "Portuguese",
    "id": "Indonesian", "it": "Italian", "ko": "Korean", "ru": "Russian",
    "th": "Thai", "vi": "Vietnamese", "ja": "Japanese", "tr": "Turkish",
    "hi": "Hindi", "ms": "Malay", "nl": "Dutch", "sv": "Swedish",
    "da": "Danish", "fi": "Finnish", "pl": "Polish", "cs": "Czech",
    "fil": "Filipino", "fa": "Persian", "el": "Greek", "ro": "Romanian",
    "hu": "Hungarian", "mk": "Macedonian",
}
QWEN3_LANGUAGE_CODES = {name.lower(): code for code, name in QWEN3_LANGUAGES.items()}
PROMPT_SEPARATORS = re.compile(r"[\s,，.。、:：;；!！?？\-—]+")


def decode_language(identifier, model_type):
    code = identifier.strip().lower().replace("_", "-").split("-")[0]
    if not code or code == "auto":
        return None
    return QWEN3_LANGUAGES.get(code) if model_type == "qwen3_asr" else code


def result_language(result, model_type, text):
    """Qwen 可按内部块返回语种列表；没有单一的语种时留空。"""
    language = getattr(result, "language", None)
    values = language if isinstance(language, list) else [language]
    codes = set()
    for value in values:
        if not isinstance(value, str):
            return None
        value = value.strip().lower()
        code = QWEN3_LANGUAGE_CODES.get(value) if model_type == "qwen3_asr" else value
        if not code or not re.fullmatch("[a-z]{2,3}", code):
            return None
        codes.add(code)
    code = next(iter(codes)) if len(codes) == 1 else None
    # 混说时模型有时把含汉字的整段标为英文，导致翻译成英文时跳过整段。
    if code == "en" and re.search(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]", text):
        return None
    return code


def detect_model_type(model_dir):
    """读 config.json 区分模型类型；读不到就按 Whisper 处理（兼容旧模型目录）。"""
    try:
        with open(os.path.join(model_dir, "config.json"), encoding="utf-8") as fh:
            return json.load(fh).get("model_type", "whisper")
    except (OSError, ValueError):
        return "whisper"


def is_hotword_recitation(text, hotwords):
    """拦截照抄一整串词表；单独说出 API 等热词是有效转写。"""
    return len(hotwords) >= 3 and (
        PROMPT_SEPARATORS.sub("", text).casefold()
        == PROMPT_SEPARATORS.sub("", " ".join(hotwords)).casefold()
    )


def restore_spelled_acronyms(text, hotwords):
    """把转写里逐字母的写法还原为词表里的缩写。"""
    for word in hotwords:
        if re.fullmatch(r"[A-Z]{2,}", word):
            letters = r"[ \t]+".join(word)
            pattern = rf"(?<![A-Za-z0-9]){letters}(?![A-Za-z0-9])"
            text = re.sub(pattern, word, text, flags=re.IGNORECASE | re.ASCII)
    return text


def is_prompt_echo(text, prompt):
    """噪声段上模型可能把提示词本身当成转写结果吐出来（Whisper 的
    initial_prompt、Qwen3-ASR 的 system_prompt 都有这毛病）。
    输出与提示高度重合就整段丢弃。"""
    if not prompt:
        return False
    t = PROMPT_SEPARATORS.sub("", text).lower()
    p = PROMPT_SEPARATORS.sub("", prompt).lower()
    if not t or not p:
        return False
    # 整段提示被原样吐出（可能夹几个语气词）。
    if p in t:
        return True
    # 输出是提示的片段：至少 5 个字才算，避免误伤「普通话」这类正常短词。
    if len(t) >= 5 and t in p:
        return True
    # 输出 80% 以上的字符按顺序来自提示，视为回声（容忍少量改写）。
    if len(t) >= 8:
        prev = [0] * (len(p) + 1)
        for ca in t:
            cur = [0]
            for j, cb in enumerate(p, 1):
                cur.append(prev[j - 1] + 1 if ca == cb else max(prev[j], cur[j - 1]))
            prev = cur
        if prev[-1] / len(t) >= 0.8:
            return True
    return False


def trim_repetition(text):
    """LLM 解码器在噪声段上会陷入重复循环（如「那卡就，」重复几百遍，
    一直生成到 token 上限）。发现连续重复的短语就截断到第一次出现处，
    保留之前的有效内容。正常语句里的少量重复（「二十三楼，二十三楼」）不受影响。"""
    n = len(text)
    if n < 24:
        return text
    for plen in range(1, 9):
        need = 6 if plen == 1 else 4
        i = 0
        while i + plen * need <= n:
            phrase = text[i:i + plen]
            count = 1
            while text[i + count * plen:i + (count + 1) * plen] == phrase:
                count += 1
            if count >= need:
                return text[:i + plen].rstrip("，。、！？,.!? ")
            i += 1
    return text


def emit(payload):
    sys.stdout.write(json.dumps(payload, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def log(message):
    sys.stderr.write("[stt] " + message + "\n")
    sys.stderr.flush()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", required=True)
    parser.add_argument("--language", default="auto")
    parser.add_argument("--hotwords", default="")
    parser.add_argument("--prompt", default="")
    args = parser.parse_args()

    hotwords = [word.strip() for word in args.hotwords.split(",") if word.strip()]
    model_type = detect_model_type(args.model)
    # 默认简体提示只给 Whisper：它偶尔输出繁体，需要 prompt 压住。
    # Qwen3-ASR 默认就输出简体，系统提示反而容易在噪声段被原样吐出来。
    prompt = args.prompt
    if not prompt and model_type == "whisper" and args.language.lower() in ("zh", "zh-hans", "zh-cn"):
        prompt = "以下是普通话会议记录，请用简体中文转写。"

    language = decode_language(args.language, model_type)
    from mlx_audio.stt import load

    started = time.time()
    model = load(args.model)
    try:
        segmenter = Segmenter(SileroVAD())
        vad = "silero"
    except Exception as exc:
        log("Silero VAD 不可用，回退能量检测：%s" % exc)
        segmenter = Segmenter(EnergyVAD())
        vad = "energy"
    log("ready in %.2fs model=%s language=%s vad=%s hotwords=%d" % (
        time.time() - started, model_type, language or "auto", vad, len(hotwords)
    ))
    emit({"type": "ready"})

    chunks = queue.Queue()

    def transcribe(segment):
        start, end, audio = segment
        began = time.time()
        try:
            if model_type == "qwen3_asr":
                result = model.generate(
                    audio,
                    language=language,
                    hotwords=hotwords or None,
                    system_prompt=prompt or None,
                    # 限制噪声引发的重复解码，避免一句拖上数十秒。
                    max_tokens=512,
                )
            else:
                result = model.generate(
                    audio,
                    language=language,
                    hotwords=hotwords or None,
                    initial_prompt=prompt or None,
                )
            text = (result.text or "").strip()
        except Exception as exc:  # 单句失败不应终止整个会话
            emit({"type": "error", "message": "%s: %s" % (type(exc).__name__, exc)})
            return
        trimmed = trim_repetition(text)
        if len(trimmed) < len(text):
            log("截断重复循环: %d -> %d 字" % (len(text), len(trimmed)))
        text = restore_spelled_acronyms(trimmed, hotwords)
        if not text:
            return
        if any(marker in text for marker in HALLUCINATION_MARKERS):
            log("丢弃幻觉片段: %s" % text[:30])
            return
        if is_hotword_recitation(text, hotwords):
            log("丢弃热词背诵片段: %s" % text[:40])
            return
        if is_prompt_echo(text, prompt):
            log("丢弃提示回声片段: %s" % text[:40])
            return
        emit({
            "type": "final",
            "text": text,
            "start": round(start, 3),
            "end": round(end, 3),
            "elapsed": round(time.time() - began, 3),
            "language": result_language(result, model_type, text),
        })

    def worker():
        # MLX 的 stream 上下文会切换默认设备；检测与解码在同一线程串行完成。
        # 主线程继续读管道，避免解码时阻塞音频采集。
        while (samples := chunks.get()) is not None:
            for segment in segmenter.feed(samples):
                transcribe(segment)
        for segment in segmenter.flush():
            transcribe(segment)

    thread = threading.Thread(target=worker, daemon=True)
    thread.start()

    stdin = sys.stdin.buffer
    remainder = b""
    while True:
        try:
            # read(n) 会等凑满约两秒的音频；read1 立即处理当前写进管道的数据。
            chunk = stdin.read1(1 << 16)
        except KeyboardInterrupt:
            break
        if not chunk:
            break
        chunk = remainder + chunk
        usable = len(chunk) - (len(chunk) % 2)
        remainder = chunk[usable:]
        if not usable:
            continue
        samples = np.frombuffer(chunk[:usable], dtype="<i2").astype(np.float32) / INT16_SCALE
        chunks.put(samples)

    chunks.put(None)
    thread.join(timeout=30)
    log("done")
    return 0


if __name__ == "__main__":
    sys.exit(main())
