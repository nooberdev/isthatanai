"""is-that-an-ai native — detección de agentes de IA vs humanos en apps nativas.

Port de referencia de `spec/SPEC.md`. Solo números, sin red ni persistencia.
"""

from .detector import (
    AI_MIN,
    DECISIVE,
    Detector,
    EVIDENCE_MIN,
    HUMAN_MAX,
    SIGNATURE_IDS,
    Signature,
    Verdict,
)

__all__ = [
    "AI_MIN",
    "DECISIVE",
    "Detector",
    "EVIDENCE_MIN",
    "HUMAN_MAX",
    "SIGNATURE_IDS",
    "Signature",
    "Verdict",
]

__version__ = "1.0.0"