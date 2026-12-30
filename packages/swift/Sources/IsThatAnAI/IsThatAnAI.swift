// IsThatAnAI.swift — fachada pública y reexportación de la ABI C.

// Reexporta los tipos C (ist_config, ist_signature, ist_verdict) y las
// declaraciones de la ABI común para consumidores Swift que importen IsThatAnAI.
@_exported import CIsThatAnAI

// La API Swift (Detector, Config, Verdict, Signature, VerdictState) está en
// Detector.swift y las exportaciones @_cdecl de la ABI C en CABI.swift.
