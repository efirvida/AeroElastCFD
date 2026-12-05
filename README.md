# AeroElastCFD (nombre provisional)

Distribución propia y reducida de OpenFOAM (GPL-3.0-or-later) para el lado
fluido de AeroElast. No es "OpenFOAM": la marca no puede usarse en el nombre.

- **Build:** `Makefile` (orden y centinelas) + un script por componente en
  `scripts/`, versiones en `versions.conf`. `make help`. `make dev` verificado
  de punta a punta en Fedora 44; ver `docs/dependencies.md`.
- **Dependencias de build (por SO):** `docs/dependencies.md`.
- **Plugins:** viven en `../openfoam-fsi-plugins` (no se mueven aquí ni se
  clonan: `PLUGINS_DIR` apunta a ese checkout relativo). El adaptador enlaza
  `libprecice`, así que `make dev` compila antes `dep-precice` (preCICE 3.5.0
  desde fuente si `pkg-config libprecice` no lo encuentra) y sus dependencias
  Boost/Eigen/libxml2/PETSc si el sistema no las tiene.
- **Entorno:** PC local. SDumont no se usa para este proyecto.

## Siguiente paso

Piloto v2606: compilar `OpenFOAM-v2606`, `wmake` de los 5 plugins de
`../openfoam-fsi-plugins` contra él, y comparar el tiempo por paso de un caso
Phase VI frente a v2506. El resultado decide el pin de versión.

## Instalar en un entorno conda

```sh
conda activate miEntorno
curl -fsSL https://github.com/efirvida/AeroElastCFD/releases/latest/download/install.sh | bash
conda deactivate && conda activate miEntorno   # carga OpenFOAM, preCICE y los plugins
```

El tarball trae su propio Open MPI y librerías; no instales `openmpi` de conda en el mismo entorno.
