#!/usr/bin/env python3
"""Render the VRAM write log of scripts/run_sim.sh as PNG frames and frames/invaders.gif."""

import argparse
import os
import sys

from PIL import Image

FRAMES_DIR = "frames"


def read_frames(path, n_pixels):
    """Yield the framebuffer at each FRAME_TICK, then once more if writes follow the last one."""
    framebuffer = [0] * n_pixels
    pending = True
    with open(path) as log:
        for line in log:
            if not line.endswith("\n"):
                break  # an interrupted simulation leaves a truncated last line
            if line.startswith("FRAME_TICK"):
                yield framebuffer
                pending = False
                continue
            address, pixel = (int(word, 16) for word in line.split())
            index = address // 4  # DDR-relative byte address, one 32-bit word per pixel
            if index < n_pixels:
                framebuffer[index] = pixel
                pending = True
    if pending:
        yield framebuffer


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("vram_file", nargs="?", default="sim/vram_writes.txt")
    parser.add_argument("--width", type=int, default=320)
    parser.add_argument("--height", type=int, default=240)
    parser.add_argument("--scale", type=int, default=2, help="upscale factor")
    parser.add_argument("--gif-delay", type=int, default=200, help="ms per frame")
    args = parser.parse_args()
    if not os.path.exists(args.vram_file):
        sys.exit(f"ERROR: {args.vram_file} not found, run scripts/run_sim.sh first")

    os.makedirs(FRAMES_DIR, exist_ok=True)
    size = (args.width, args.height)
    frames = []
    for framebuffer in read_frames(args.vram_file, args.width * args.height):
        image = Image.new("RGB", size)
        image.putdata([(p >> 16 & 0xFF, p >> 8 & 0xFF, p & 0xFF) for p in framebuffer])
        image = image.resize([args.scale * n for n in size], Image.NEAREST)
        image.save(f"{FRAMES_DIR}/frame_{len(frames):04d}.png")
        frames.append(image)

    print(f"{len(frames)} frame(s) saved to {FRAMES_DIR}/")
    if len(frames) > 1:
        frames[0].save(
            f"{FRAMES_DIR}/invaders.gif",
            save_all=True,
            append_images=frames[1:],
            duration=args.gif_delay,
            loop=0,
        )


if __name__ == "__main__":
    main()
