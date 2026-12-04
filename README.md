# AeroElastCFD (nombre provisional)

Distribución propia y reducida de OpenFOAM (GPL-3.0-or-later) para el lado
fluido de AeroElast. No es "OpenFOAM": la marca no puede usarse en el nombre.

- **Build:** `Makefile` (orden y centinelas) + un script por componente en
  `scripts/`, versiones en `versions.conf`. `make help`. Nunca ejecutado de
  punta a punta; ver `docs/dependencies.md`. `tools/build-minimal-openfoam.sh`
  es el script monolítico anterior y se retira cuando el nuevo flujo reproduzca
  su resultado.
- **Dependencias de build (por SO):** `docs/dependencies.md`.
- **Plugins:** viven en `../openfoam-fsi-plugins` (no se mueven aquí).
- **Entorno:** PC local. SDumont no se usa para este proyecto.

## Siguiente paso

Piloto v2606: compilar `OpenFOAM-v2606`, `wmake` de los 5 plugins de
`../openfoam-fsi-plugins` contra él, y comparar el tiempo por paso de un caso
Phase VI frente a v2506. El resultado decide el pin de versión.
