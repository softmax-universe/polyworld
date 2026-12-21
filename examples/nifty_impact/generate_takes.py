"""Optional PyTorch authoring pass. The Nim packer uses the reviewed takes in moves/."""
import argparse
from pathlib import Path

import numpy as np
import torch
from kimodo import load_model
from kimodo_qwen_encoder import QwenKimodoEncoder
from scipy.spatial.transform import Rotation


# Retain the original prompt batches, including unused candidates. Changing
# the batch size or ordering changes the diffusion noise for each take.
prompts = {
    "Idle": "A person in a ready athletic stance standing with feet shoulder width apart gently shifting from foot to foot, keeping both hands down by the waist.",
    "Bounce": "A tennis player is bouncing lightly on the balls of their feet waiting to receive a serve, holding their hands at waist height.",
    "Await": "The person stands, slightly crouched forward, knees slightly bent, arms hanging loosely and swaying from side to side.",
    "Thrust": "The man thrusts both arms straight forward at chest height and then pulls them back in one quick motion.",
    "Ready": "A basketball player is in a low defensive stance with feet spread apart and arms held low to the sides, bouncing slightly from side to side.",
    "Pace": "A person is walking forward at a normal speed.",
    "Stand": "A person lying flat on their back on the floor quickly sits up and stands up.",
    "Push": "A person quickly shoves a heavy door open straight ahead with both palms at shoulder height.",
    "Shot": "A man takes two running steps and kicks a football hard with his right foot. He swings his arms out to the sides for balance.",
    "Jump": "A person takes a big running jump high into the air with one knee lifted up to their chest and lands back on the ground.",
    "Drive": "A person is running forward as fast as possible with long strides and arms pumping.",
    "Pass": "A person kicks a soccer ball with the right foot.",
    "Kick": "A soccer player steps forward with the left foot and forcefully kicks a soccer ball on the ground straight ahead with the right foot, following through and returning to a ready stance.",
    "Run": "An athlete is already sprinting rapidly straight forward, driving the knees high and pumping the arms vigorously. They keep running fast.",
    "Leap": "A person runs forward and then leaps over an obstacle in front of them.",
    "Jab": "A boxer in a fighting stance throws one powerful straight right punch forward at chest height then quickly returns to guard.",
    "Guard": "A soccer defender stands with feet apart, knees bent and arms slightly out, shifting weight from side to side, ready for action.",
    "Shove": "A person braces their legs and lunges forward, forcefully pushing someone straight ahead with both hands then regaining balance.",
    "Hook": "A person reaches forward with both hands, grabs a thick rope and yanks it hard towards their waist, leaning back.",
    "Rally": "A soccer player celebrates a goal by hopping up and down in place and pumping both fists high above their head.",
    "Fall": "A person gets hit in the chest, falls backward and lands flat on their back on the ground.",
    "Burst": "A person raises both hands high overhead and slams both fists down onto the ground in front of their feet, crouching very low.",
    "Volley": "An athlete jumps straight up and performs a powerful jumping front kick with their right leg, then lands on both feet.",
    "Walk": "An athlete walks quickly straight forward at a steady pace with a natural arm swing.",
}

batches = {
    34: (32, ["Idle", "Bounce", "Await", "Thrust"]),
    47: (32, ["Kick", "Run", "Leap", "Jab"]),
    51: (32, ["Guard", "Shove", "Hook", "Rally"]),
    55: (32, ["Fall", "Burst", "Volley", "Walk"]),
    86: (27, ["Shot", "Jump", "Drive", "Pass"]),
    127: (32, ["Ready", "Pace", "Stand", "Push"]),
}

# SOMA77 indices in the Bones order of motion.nim.
bones = [0, 1, 2, 3, 4, 6, 11, 12, 13, 14, 39, 40, 41, 42, 67, 68, 69, 70, 72, 73, 74, 75]
windows = {
    "Guard": (0, 54), "Bounce": (0, 54), "Shot": (28, 51), "Jab": (18, 39),
    "Thrust": (5, 25), "Hook": (12, 60), "Jump": (14, 39), "Pass": (13, 50),
    "Fall": (4, 54), "Stand": (10, 64), "Rally": (5, 60), "Drive": (10, 31),
    "Burst": (9, 58), "Pace": (18, 54),
}


@torch.inference_mode()
def generate(model, seed, folder):
    steps, names = batches[seed]
    torch.manual_seed(seed)
    out = model(prompts=[prompts[name] for name in names], num_frames=72,
                num_denoising_steps=steps, return_numpy=False, post_processing=False)
    for i, name in enumerate(names):
        if name not in windows:
            continue
        root = out["posed_joints"][i, :, 0].float().cpu().numpy()
        rotations = out["global_rot_mats"][i].float().cpu().numpy()[:, bones]
        quats = Rotation.from_matrix(rotations.reshape(-1, 3, 3)).as_quat().reshape(72, -1)
        samples = np.column_stack((np.arange(72), root * 1000, quats * 10000))
        start, end = windows[name]
        path = folder / f"{name}{seed}.txt"
        np.savetxt(path, np.rint(samples[start:end + 1]).astype(int), fmt="%d", encoding="ascii")
        print(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--batch", type=int, choices=batches)
    parser.add_argument("--adapter", default="ubaada/kimodo-qwen3-0.6b-adapter")
    parser.add_argument("--device", default="cpu")
    args = parser.parse_args()
    folder = Path("tmp/nifty_impact/candidates")
    folder.mkdir(parents=True, exist_ok=True)
    torch.set_num_threads(10)
    encoder = QwenKimodoEncoder.from_pretrained(args.adapter, device=args.device, dtype="float32")
    model = load_model("Kimodo-SOMA-RP-v1.2", device=args.device, text_encoder=encoder)
    for seed in ([args.batch] if args.batch else batches):
        generate(model, seed, folder)


if __name__ == "__main__":
    main()
