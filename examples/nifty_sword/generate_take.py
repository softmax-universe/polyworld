"""Optional PyTorch authoring pass, using the Kimodo setup from nifty_impact."""
import argparse
from pathlib import Path

import numpy as np
import torch
from kimodo import load_model
from kimodo_qwen_encoder import QwenKimodoEncoder
from scipy.spatial.transform import Rotation


# The batch order affects diffusion noise. See README.md for the selected takes.
batches = {"spin": [
    "A swordswoman holds a sword in her right hand out to her right side. She quickly spins around a full 360 degrees and slashes the sword across her body, ending in a low wide stance.",
    "A martial artist quickly spins around once and lunges forward, swinging a long sword in the right hand horizontally from right to left with great force.",
    "A person does a fast full turn to the left with arms outstretched, then takes a big step forward with their right foot and swings their right arm across their chest.",
    "A ninja leaps into the air, spinning around once, swinging a sword with the right arm and landing in a low crouch with legs spread wide.",
], "aerial": [
    "A person does a backflip.",
    "A gymnast performs a cartwheel to the left.",
    "A person jumps up and does a backwards somersault in the air.",
    "A martial artist performs a butterfly twist kick.",
]}
# SOMA77 indices in the same order as the Impact takes.
bones = [0, 1, 2, 3, 4, 6, 11, 12, 13, 14, 39, 40, 41, 42, 67, 68, 69, 70, 72, 73, 74, 75]


@torch.inference_mode()
def generate(model, batch, seed, folder):
    prompts = batches[batch]
    torch.manual_seed(seed)
    out = model(prompts=prompts, num_frames=72, num_denoising_steps=32,
                return_numpy=False, post_processing=False)
    for i in range(len(prompts)):
        root = out["posed_joints"][i, :, 0].float().cpu().numpy()
        rotations = out["global_rot_mats"][i].float().cpu().numpy()[:, bones]
        quats = Rotation.from_matrix(rotations.reshape(-1, 3, 3)).as_quat().reshape(72, -1)
        samples = np.column_stack((np.arange(72), root * 1000, quats * 10000))
        path = folder / f"{batch}{seed}_{i}.txt"
        np.savetxt(path, np.rint(samples).astype(int), fmt="%d", encoding="ascii")
        print(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adapter", default="ubaada/kimodo-qwen3-0.6b-adapter")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--batch", choices=batches, default="spin")
    parser.add_argument("--seeds", nargs="+", type=int, default=[28])
    args = parser.parse_args()
    folder = Path("tmp/nifty_sword/candidates")
    folder.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(10)
    encoder = QwenKimodoEncoder.from_pretrained(args.adapter, device=args.device, dtype="float32")
    model = load_model("Kimodo-SOMA-RP-v1.2", device=args.device, text_encoder=encoder)
    for seed in args.seeds:
        generate(model, args.batch, seed, folder)


if __name__ == "__main__":
    main()
