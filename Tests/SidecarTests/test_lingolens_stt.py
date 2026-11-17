import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "Resources" / "stt"))
from lingolens_stt import decode_language, is_hotword_recitation, restore_spelled_acronyms, result_language
from speech_segmenter import FRAME, SAMPLE_RATE, Segmenter, SileroVAD


class SegmenterTests(unittest.TestCase):
    def setUp(self):
        # 用每帧的第一个样本代替 VAD 结果，单独验证分句与音频保留。
        self.segmenter = Segmenter(lambda frame: float(frame[0]))

    def test_discards_short_false_activation(self):
        scores = [0.4] * 80 + [0.9] * 2 + [0.1] * 30
        self.assertEqual(self.segmenter.feed(self.pcm(scores)), [])
        self.assertEqual(self.segmenter.flush(), [])

    def test_keeps_short_utterance_and_partial_frame_at_eof(self):
        samples = np.concatenate((self.pcm([0] * 50 + [0.9] * 7), np.full(119, 0.9, np.float32)))
        for offset in range(0, len(samples), 701):
            self.assertEqual(self.segmenter.feed(samples[offset:offset + 701]), [])
        [(start, end, audio)] = self.segmenter.flush()
        self.assertLess(start, 50 * FRAME / SAMPLE_RATE)
        self.assertLess(50 * FRAME / SAMPLE_RATE - start, 0.5)
        self.assertEqual(end, len(samples) / SAMPLE_RATE)
        np.testing.assert_array_equal(audio, samples[round(start * SAMPLE_RATE):])
        self.assertEqual(self.segmenter.flush(), [])

    def test_keeps_speech_across_short_pause_and_separates_next_sentence(self):
        # 两段语音间停顿 448 ms，句末停顿更长，两句应及时输出且不重叠。
        first = self.pcm([0.9] * 12 + [0.1] * 14 + [0.8] * 12 + [0.1] * 22)
        [(start, end, audio)] = self.segmenter.feed(first)
        self.assertEqual(start, 0)
        self.assertGreaterEqual(end, 38 * FRAME / SAMPLE_RATE)
        self.assertLess(end, len(first) / SAMPLE_RATE)
        self.assertEqual(len(audio), round(end * SAMPLE_RATE))

        [(next_start, _, _)] = self.segmenter.feed(self.pcm([0.9] * 12 + [0.1] * 22))
        self.assertGreaterEqual(next_start, end)

    @staticmethod
    def pcm(scores):
        return np.repeat(np.asarray(scores, dtype=np.float32), FRAME)


class VoiceDetectionTests(unittest.TestCase):
    def test_bundled_model_rejects_loud_hum_and_transients(self):
        t = np.arange(4 * SAMPLE_RATE) / SAMPLE_RATE
        hum = (0.12 * np.sin(2 * np.pi * 110 * t)).astype(np.float32)
        samples = hum.copy()
        for offset in (SAMPLE_RATE, 2 * SAMPLE_RATE):
            samples[offset:offset + 800] += np.linspace(0.3, 0, 800, dtype=np.float32)
        for fixture in (hum, samples):
            segmenter = Segmenter(SileroVAD())
            self.assertEqual(segmenter.feed(fixture), [])
            self.assertEqual(segmenter.flush(), [])


class LanguageTests(unittest.TestCase):
    def test_auto_lets_both_models_identify_language(self):
        self.assertIsNone(decode_language("auto", "qwen3_asr"))
        self.assertIsNone(decode_language("auto", "whisper"))
        self.assertEqual(decode_language("zh-Hans", "qwen3_asr"), "Chinese")
        self.assertEqual(decode_language("fr", "qwen3_asr"), "French")
        self.assertEqual(decode_language("en-US", "whisper"), "en")

    def test_reports_language_only_if_model_identifies_one(self):
        self.assertEqual(result_language(SimpleNamespace(language=["English"]), "qwen3_asr", "Check the API."), "en")
        self.assertEqual(result_language(SimpleNamespace(language="zh"), "whisper", "先看一下 API。"), "zh")
        self.assertIsNone(result_language(SimpleNamespace(language=["Chinese", "English"]), "qwen3_asr", "先看 API。"))
        self.assertIsNone(result_language(SimpleNamespace(language=["None"]), "qwen3_asr", "看看"))

    def test_mixed_text_does_not_inherit_monolingual_english_label(self):
        result = SimpleNamespace(language=["English"])
        text = "我们先查一下 API latency，然后再确认 deadline。"
        self.assertIsNone(result_language(result, "qwen3_asr", text))

    def test_joins_spelled_acronyms_from_hotwords(self):
        text = "先用E S查，再确认 a p i latency 和 C D。"
        self.assertEqual(restore_spelled_acronyms(text, ["ES", "API"]), "先用ES查，再确认 API latency 和 C D。")

    def test_keeps_spoken_hotword_but_discards_whole_list_echo(self):
        hotwords = ["API", "PRD", "deadline"]
        self.assertFalse(is_hotword_recitation("API。", hotwords))
        self.assertFalse(is_hotword_recitation("API，PRD。", hotwords))
        self.assertTrue(is_hotword_recitation("api，PRD，deadline。", hotwords))


if __name__ == "__main__":
    unittest.main()
