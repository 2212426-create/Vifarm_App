"""ConAlign unit tests: model architecture, training loop, early stopping, and data loaders."""
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from src.models.conalign.data import load_conalign_data, raw_rating_frames
from src.models.conalign.model import DualTowerMF
from src.models.conalign.train import EarlyStopping, setup_seed, train_conalign

HAS_COAT = (ROOT / "data/raw/coat/train.ascii").is_file()
HAS_YAHOO = (ROOT / "data/raw/yahoo/ydata-ymusic-rating-study-v1_0-train.txt").is_file()


class ConAlignModelArchitectureTest(unittest.TestCase):
    def test_dual_tower_forward_and_alignment(self):
        users, items = torch.tensor([0, 1, 2, 2]), torch.tensor([3, 0, 1, 4])
        torch.manual_seed(7)
        model = DualTowerMF(5, 6, dim=4, alignment_weight=0.2)
        biased_probs, unbiased_probs, align = model(users, items)

        self.assertEqual(biased_probs.shape, (4,))
        self.assertEqual(unbiased_probs.shape, (4,))
        self.assertEqual(align.shape, (4,))
        self.assertTrue(torch.all(biased_probs >= 0.0) and torch.all(biased_probs <= 1.0))
        self.assertTrue(torch.all(unbiased_probs >= 0.0) and torch.all(unbiased_probs <= 1.0))
        self.assertTrue(torch.all(align >= 0.0))

    def test_copy_biased_to_unbiased(self):
        model = DualTowerMF(5, 6, dim=4, alignment_weight=0.2)
        model.copy_biased_to_unbiased()
        self.assertTrue(torch.equal(model.user_latent_biased.weight, model.user_latent_unbiased.weight))
        self.assertTrue(torch.equal(model.item_latent_biased.weight, model.item_latent_unbiased.weight))
        self.assertTrue(torch.equal(model.user_bias_biased.weight, model.user_bias_unbiased.weight))
        self.assertTrue(torch.equal(model.item_bias_biased.weight, model.item_bias_unbiased.weight))

    @unittest.skipUnless(HAS_COAT and HAS_YAHOO, "Coat/Yahoo raw data unavailable")
    def test_raw_rating_frames_structure(self):
        for dataset in ("coat", "yahooR3"):
            biased, random = raw_rating_frames(dataset)
            self.assertListEqual(list(biased.columns), ["uid", "iid", "rating"])
            self.assertListEqual(list(random.columns), ["uid", "iid", "rating"])
            self.assertGreater(len(biased), 0)
            self.assertGreater(len(random), 0)

    @unittest.skipUnless(HAS_COAT, "Coat raw data unavailable")
    def test_two_epoch_training_pipeline_on_coat(self):
        setup_seed(0)
        data = load_conalign_data("coat", seed=0)
        with tempfile.TemporaryDirectory() as folder:
            result = train_conalign(
                data,
                "coat",
                seed=0,
                device="cpu",
                checkpoint_dir=folder,
                verbose=False,
                overrides=dict(pretrain_epochs=2, finetune_epochs=2),
            )
            self.assertEqual(len(result["history"]["stage1"]), 2)
            self.assertEqual(len(result["history"]["stage2"]), 2)
            self.assertIn("test_unbiased", result["source_metrics"])
            self.assertIn("test_biased", result["source_metrics"])
            self.assertTrue(Path(result["checkpoint_path"]).is_file())


class ConAlignBenchmarkDeviceTest(unittest.TestCase):
    def test_automatic_device_is_resolved_once_for_data_and_model(self):
        from experiments.workflows import run_all_benchmarks as benchmark

        with patch.object(benchmark, "load_conalign_data", return_value={}) as load, patch.object(
            benchmark, "train_conalign", side_effect=RuntimeError("stop")
        ) as train, self.assertRaises(RuntimeError):
            benchmark.run_conalign("coat", device=None)
        resolved = benchmark.get_device(None)
        self.assertEqual(load.call_args.kwargs["device"], resolved)
        self.assertEqual(train.call_args.kwargs["device"], resolved)


class ConAlignEarlyStoppingTest(unittest.TestCase):
    def test_best_state_survives_later_training_steps(self):
        model = torch.nn.Linear(2, 1)
        stopper = EarlyStopping(model, patience=3)
        stopper.check(0.9, 0)
        expected = {key: tensor.clone() for key, tensor in model.state_dict().items()}
        with torch.no_grad():
            model.weight.add_(1.0)
        stopper.check(0.1, 1)
        for key, tensor in expected.items():
            self.assertTrue(torch.equal(stopper.best_state[key], tensor), key)


def write_kuairand_logs(folder):
    """Tiny KuaiRand-Pure logs covering 08/04-08/05 with the three file names."""
    import numpy as np
    import pandas as pd

    rng = np.random.default_rng(3)
    days = pd.date_range("2022-04-08", "2022-05-08").strftime("%Y%m%d").astype(int)

    def frame(first, last, rows):
        dates = days[(days >= first) & (days <= last)]
        return pd.DataFrame(
            {
                "user_id": rng.integers(0, 6, rows),
                "video_id": rng.integers(0, 12, rows),
                "date": rng.choice(dates, rows),
                "is_click": rng.integers(0, 2, rows),
            }
        )

    frame(20220408, 20220421, 120).to_csv(Path(folder) / "log_standard_4_08_to_4_21_pure.csv", index=False)
    frame(20220422, 20220508, 150).to_csv(Path(folder) / "log_standard_4_22_to_5_08_pure.csv", index=False)
    frame(20220422, 20220508, 150).to_csv(Path(folder) / "log_random_4_22_to_5_08_pure.csv", index=False)


class ConAlignKuaiRandWindowTest(unittest.TestCase):
    def test_paper_window_trains_on_22_04_to_05_05_only(self):
        import pandas as pd

        with tempfile.TemporaryDirectory() as data_dir:
            write_kuairand_logs(data_dir)
            port = load_conalign_data("kuairand", data_dir=data_dir)
            logs = [
                pd.read_csv(Path(data_dir) / name)
                for name in ("log_standard_4_22_to_5_08_pure.csv", "log_random_4_22_to_5_08_pure.csv")
            ]
        self.assertEqual((port["info"]["window"], port["info"]["train_dates"]), ("paper", [20220422, 20220505]))
        users = pd.unique(pd.concat([logs[0]["user_id"], logs[1]["user_id"]]))
        items = pd.unique(pd.concat([logs[0]["video_id"], logs[1]["video_id"]]))
        self.assertEqual((port["n_users"], port["n_items"]), (len(users), len(items)))
        for log, name in zip(logs, ("train_biased", "train_unbiased")):
            train = log[(log["date"] >= 20220422) & (log["date"] <= 20220505)]
            pairs = set(
                zip(
                    train["user_id"].map({u: k for k, u in enumerate(users)}),
                    train["video_id"].map({i: k for k, i in enumerate(items)}),
                )
            )
            got = set(map(tuple, port[name].coalesce().indices().T.tolist()))
            self.assertEqual(got, pairs, name)
        self.assertGreater(sum(log["date"].between(20220501, 20220505).sum() for log in logs), 0)

    def test_rejects_unknown_window(self):
        with self.assertRaises(ValueError):
            load_conalign_data("kuairand", kuairand_window="intended")


if __name__ == "__main__":
    unittest.main()
