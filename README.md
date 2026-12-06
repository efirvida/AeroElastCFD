# AeroElastCFD (nombre provisional)

Aquí está el solver CFD que usa AeroElast para el lado fluido de sus
simulaciones fluido-estructura: un OpenFOAM v2606 recortado a lo que hace falta
(enteros de 64 bits, doble precisión), con los plugins de
[openfoam-fsi-plugins](https://github.com/efirvida/openfoam-fsi-plugins) y
preCICE ya compilados y funcionando juntos. Es software libre, GPL-3.0-or-later.

Este repositorio no incluye el código de OpenFOAM ni el de los plugins: es el
sistema de build que los descarga, los compila y los empaqueta en tarballs
listos para instalar. Y aunque se base en OpenFOAM, no es OpenFOAM, porque ese
nombre es una marca registrada y por eso no aparece en el del proyecto.

## Usar una release

```sh
conda activate miEntorno
curl -fsSL https://github.com/efirvida/AeroElastCFD/releases/latest/download/install.sh | bash
conda deactivate && conda activate miEntorno     # carga OpenFOAM, preCICE y los plugins
```

Cada release trae dos tarballs:

| Tarball | Para qué | Dependencias |
|---|---|---|
| `aeroelast-cfd-…-conda.tar.xz` | entornos conda (lo instala `install.sh`) | las instala `conda install` desde conda-forge (`conda/runtime-requirements.txt`) |
| `aeroelast-cfd-….tar.xz` (standalone) | cualquier Linux x86-64 con glibc ≥ 2.28 | ninguna: trae su propio Open MPI y librerías |

El standalone se usa con `source <ruta>/opt/aeroelast-cfd/env.sh` desde donde
se descomprima. No cargues el `openmpi` de conda en el mismo entorno que el standalone.

## Compilar

```sh
make help        # objetivos y variables
make dev         # build nativo hasta plugins verificados (sin empaquetar)
make release     # todo desde fuente + tarball standalone (PREFER=source)
make status      # qué pasos están hechos
make install     # copia el paquete a PREFIX (por defecto /opt/aeroelast-cfd)
```

Todo se crea bajo `./build` (`BUILD_ROOT`, ignorado por git; ~10–15 GB).
`make` solo ordena y recuerda qué pasos están hechos (`build/stamps/`); cada
paso es un script idempotente en `scripts/` que también se puede ejecutar a mano.

Orden de los pasos:

1. `check`: herramientas del sistema (g++ ≥ 8, flex, bison, cmake, make, git, curl, tar, xz, pkg-config) y espacio.
2. `configure`: para cada dependencia decide **sistema o fuente** comprobando versión y ABI (no solo que exista) y lo guarda en `build/build.conf`.
3. `deps`: compila desde fuente lo que `configure` no encontró utilizable: Open MPI, scotch y metis (64 bits), FFTW y, para el adaptador, Boost, Eigen, libxml2, PETSc, SLEPc y preCICE 3.5.
4. `openfoam-clone`, `openfoam-src`, `openfoam-apps`: clona el tag `FOAM_TAG` de OpenFOAM y compila `src/` y las aplicaciones de `scripts/apps.list`.
5. `plugins-clone`, `plugins`: **clona** `PLUGINS_URL` en `PLUGINS_REF` (por defecto `main` de GitHub) y lo compila contra ese OpenFOAM. Si `PLUGINS_DIR` ya apunta a un checkout, se usa tal cual.
6. `verify`: comprueba librerías, que los 5 plugins enlacen sin símbolos indefinidos y que preCICE sea visible.
7. `package`: tarball con licencia, `NOTICE`, `SOURCE.txt` (commit exacto de OpenFOAM y de los plugins) y el código fuente de los plugins.

Las versiones y URLs están en `versions.conf`. Variables útiles:
`BUILD_ROOT`, `PREFIX`, `PREFER=source`, `WITH_<DEP>=system|source`,
`PLUGINS_REF`, `PLUGINS_DIR`, `FOAM_TAG`, `EXTRA_APPS`. Detalle y paquetes por
distribución: `docs/dependencies.md`.

## Releases y CI

Cada sabor tiene dos imágenes en Docker Hub, construidas por `scripts/images.sh`:

| imagen | contenido | tag |
|---|---|---|
| `efirvida/aeroelast-cfd-build` | toolchain (Alma 8; o Miniforge + librerías conda-forge) | `alma8-<hash>`, `conda-<hash>` |
| `efirvida/aeroelast-cfd-base` | toolchain + dependencias + OpenFOAM compilado | `v2606-standalone-<hash>`, `v2606-conda-<hash>` |

- El `<hash>` sale de todo lo que entra en la imagen: `versions.conf` (salvo `PLUGINS_*`), los Dockerfiles y los scripts de build. Subir una versión (OpenFOAM, PETSc, SLEPc, preCICE, …) en `versions.conf` produce tags nuevos; las imágenes viejas no se reutilizan. Los tags sin hash (`alma8`, `v2606-conda`, …) apuntan a la última; las versiones van también como labels (`docker inspect`).
- `.github/workflows/images.yml` construye y publica las imágenes que falten (en push a `main` o a mano). Si el tag ya existe no hace nada; si no, tarda horas (OpenFOAM).
- `release.yml` (tag `v*` o a mano) usa la imagen base: solo compila los plugins, empaqueta, prueba en contenedores limpios (`scripts/smoke.sh`) y adjunta a la release. Si falla solo el smoke test, se reintenta ese job sin recompilar.
- Detalle: `docs/images.md`. Requiere la variable `DOCKERHUB_USERNAME` y el secret `DOCKERHUB_TOKEN` en el repositorio.

## Pruebas

`tools/test-matrix.sh [-m bare|full] [distro…]` ejecuta `check` y `configure` en
contenedores de Ubuntu, Debian, Alma 8/9, Arch y openSUSE, con solo el toolchain
(`bare`) o con las librerías `-dev` de la distro (`full`).

## Más información

- Dependencias de build por SO: `docs/dependencies.md`.
