# AeroElastCFD (nombre provisional)

Distribución propia y reducida de OpenFOAM (GPL-3.0-or-later) para el lado
fluido de AeroElast. No es "OpenFOAM": la marca no puede usarse en el nombre.

- **Script de build:** `tools/build-minimal-openfoam.sh` (corregido el
  2026-12-04, pero **nunca ejecutado**; necesita MPI en PATH, ver su cabecera).
- **Dependencias de build (por SO):** `docs/dependencies.md`.
- **Plugins:** viven en `../openfoam-fsi-plugins` (no se mueven aquí).
- **Entorno:** PC local. SDumont no se usa para este proyecto.

## Siguiente paso

Piloto v2606: compilar `OpenFOAM-v2606`, `wmake` de los 5 plugins de
`../openfoam-fsi-plugins` contra él, y comparar el tiempo por paso de un caso
Phase VI frente a v2506. El resultado decide el pin de versión.
