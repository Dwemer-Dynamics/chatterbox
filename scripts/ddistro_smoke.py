"""Smoke test for ddistro_component: the server's imports load, and GPU variants can run on CUDA.

It does not load the model, which restapi.py downloads from Hugging Face when the service starts.
"""
import os
import sys

import fastapi  # noqa: F401
import perth
import torch
import torchaudio  # noqa: F401
import uvicorn  # noqa: F401
from chatterbox.tts_turbo import ChatterboxTurboTTS  # noqa: F401

# perth hides a failed import of its watermarker behind None, and the model cannot load without it.
if perth.PerthImplicitWatermarker is None:
    raise SystemExit("resemble-perth's watermarker failed to import.")

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import voice_management  # noqa: F401

if os.environ.get("DDISTRO_COMPONENT_VARIANT", "cpu") != "cpu":
    if not torch.cuda.is_available():
        raise SystemExit("PyTorch cannot use the GPU.")
    print(f"CUDA works: {(torch.ones(4, device='cuda') * 2).sum().item():.0f} on {torch.cuda.get_device_name(0)}")
print(f"Chatterbox imports load (torch {torch.__version__}).")
