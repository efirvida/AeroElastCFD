# Imágenes de build

Lo caro del release es compilar las dependencias y OpenFOAM (unas 2 h). Eso vive
en una imagen base por sabor; el release solo compila los plugins encima.

```
efirvida/aeroelast-cfd-build:<alma8|conda>-<hash>          toolchain
        └── efirvida/aeroelast-cfd-base:<foam>-<sabor>-<hash>   + deps + OpenFOAM (make base)
                └── release: make package                    plugins + verify + tarball
```

## Actualizar una versión

1. Cambiar el valor en `versions.conf` (p. ej. `FOAM_TAG`, `PETSC_VERSION` y
   `SLEPC_VERSION` juntos, `PRECICE_VERSION`). Para el sabor conda, las librerías
   que conda-forge no tiene en la misma versión van en `CONDA_*`.
2. `scripts/images.sh standalone tags` muestra los tags nuevos.
3. Push a `main`: `images.yml` construye las imágenes que falten. O a mano:
   `gh workflow run images.yml -f flavour=conda`.
4. Lanzar el release; usa la imagen que corresponde a esas versiones.

Nada usa un tag movible para decidir: el release recalcula el tag con hash a
partir del commit, así que nunca compila contra una imagen de otras versiones.

## Qué entra en el hash

- Toolchain: su Dockerfile, `ALMALINUX_IMAGE`; en standalone `CMAKE_VERSION` y
  `CMAKE_SHA256` (CMake de Kitware: el de Alma 8 es 3.26 y preCICE 3.5 pide
  ≥ 3.28.3; se queda en 3.x porque CMake 4 rompe proyectos viejos como Eigen
  3.4) y `GCC_TOOLSET` (el GCC 8.5 de Alma 8 no es C++17 completo para
  preCICE; gcc-toolset enlaza lo nuevo de libstdc++ en estático, así que los
  binarios siguen corriendo con la libstdc++ y glibc 2.28 del sistema); en conda `MINIFORGE_VERSION` y la lista de paquetes ya renderizada.
- Base: el tag de la toolchain, todos los valores de `versions.conf` salvo
  `PLUGINS_*`, `docker/base.Dockerfile`, `Makefile`, `scripts/apps.list` y los
  scripts que corren en `make base` (`common`, `check`, `configure`, `render`,
  `dep-*`, `deps-site`, `openfoam-*`, `base-prune`).

Cambiar los plugins, `package.sh`, `verify.sh` o `smoke.sh` no reconstruye nada.

## Versiones de una imagen

```
docker inspect -f '{{json .Config.Labels}}' efirvida/aeroelast-cfd-base:v2606-conda
docker run --rm <imagen> cat /opt/toolchain.lock   # paquetes resueltos (rpm o conda)
```

## En local

```
scripts/images.sh conda toolchain          # construye si no existe (FORCE=1 fuerza)
scripts/images.sh conda base
docker run --rm -v "$PWD":/work/AeroElastCFD -e DIST=/work/AeroElastCFD/build/dist \
  efirvida/aeroelast-cfd-base:v2606-conda make package
```
