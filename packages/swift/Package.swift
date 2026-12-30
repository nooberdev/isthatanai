// swift-tools-version: 5.9
// Paquete SwiftPM de is-that-an-ai native v1.
// Sin dependencias externas: solo la biblioteca estándar de Swift y XCTest
// para las pruebas (Foundation no es necesaria).

import PackageDescription

let package = Package(
    name: "IsThatAnAI",
    products: [
        // Producto principal (estático o dinámico según lo pida el consumidor).
        .library(name: "IsThatAnAI", targets: ["IsThatAnAI"]),
        // Artefactos explícitos para enlazar desde C/C++/Rust/Go vía ABI.
        .library(name: "IsThatAnAIStatic", type: .static, targets: ["IsThatAnAI"]),
        .library(name: "IsThatAnAIDynamic", type: .dynamic, targets: ["IsThatAnAI"]),
    ],
    targets: [
        // Módulo C con la cabecera común de la ABI (copia exacta de spec/include/isthatanai.h).
        .target(
            name: "CIsThatAnAI",
            path: "Sources/CIsThatAnAI",
            publicHeadersPath: "include"
        ),
        // Núcleo del detector y exportaciones @_cdecl de la ABI C.
        .target(
            name: "IsThatAnAI",
            dependencies: ["CIsThatAnAI"],
            path: "Sources/IsThatAnAI"
        ),
        .testTarget(
            name: "IsThatAnAITests",
            dependencies: ["IsThatAnAI"],
            path: "Tests/IsThatAnAITests"
        ),
    ]
)
