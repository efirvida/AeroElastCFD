# Dependencias de build

Para `make dev` / `make release` (OpenFOAM v2606, Int64, DP). No se
descarga `ThirdParty-v2606`. Las librerías que falten en el sistema se compilan
desde fuente: solo se exige la cadena de herramientas, no Boost/Eigen/libxml2 ni
PETSc preinstalados.

**Estado de verificación.** Solo Fedora está comprobado (`dnf repoquery`,
2026-12-04). Las demás columnas son nombres de paquete por convención de cada
distro, **sin verificar**: confirmar con el gestor antes de darlos por buenos y
corregir esta tabla.

## Qué hace falta y por qué

| Necesidad | Obligatoria | Quién la usa |
|---|---|---|
| g++ ≥ 8 (v2606 es C++14, mínimo 7.5) | sí | todo |
| `git`, `tar`, `xz`, `pkg-config` | sí | clone, tarball, detección de preCICE |
| `flex` | sí | analizadores del árbol |
| zlib (cabeceras) | sí | `OpenFOAM` |
| MPI (OpenMPI) con `mpicc` y `mpirun` en PATH | sí | `Pstream`, `decomposePar`, plugins |
| scotch + ptscotch | para `method scotch` | `scotchDecomp`, `ptscotchDecomp` |
| metis (índice de 64 bits) | opcional | `metisDecomp` |
| FFTW3 | solo para ruido futuro | `libAcoustics` (§2.5), `randomProcesses` |
| preCICE 3.5 | para el adaptador | `precice-openfoam-adapter` |
| PETSc ≥ 3.19 | para preCICE (RBF global-iterative) | `dep-petsc.sh` |
| SLEPc (mismo major.minor que PETSc) | solvers estructurales | `dep-slepc.sh` |
| Boost ≥ 1.83 (CMake config), Eigen3 ≥ 3.4, libxml2 | al compilar preCICE | `dep-boost`, `dep-eigen`, `dep-libxml2` |

Las filas de librerías son "sistema si sirve, fuente si no": `configure` mira
versión y ABI, y el `dep-*.sh` correspondiente compila si falta. Para PETSc no
hace falta Fortran: se usa `--download-f2cblaslapack`.

Sin scotch/metis el build **no falla**: `have_scotch`/`have_metis` omiten esas
librerías y el síntoma aparece después, en `decomposePar`.

No hacen falta: KaHIP, CGAL/boost (solo `foamyHexMesh`), ADIOS2, hypre,
zoltan, VTK, ParaView, ccmio, mgridgen.

## Paquetes por distribución

| | Fedora (verificado) | Debian / Ubuntu | Arch | openSUSE |
|---|---|---|---|---|
| toolchain | `gcc-c++ flex git tar xz` | `build-essential flex git xz-utils` | `base-devel flex git` | `gcc-c++ flex git xz` |
| zlib | `zlib-devel` | `zlib1g-dev` | `zlib` | `zlib-devel` |
| pkg-config | `pkgconf-pkg-config` | `pkg-config` | `pkgconf` | `pkg-config` |
| Boost/Eigen/libxml2 (opcional) | `boost-devel eigen3-devel libxml2-devel` | `libboost-all-dev libeigen3-dev libxml2-dev` | `boost eigen libxml2` | `boost-devel eigen3-devel libxml2-devel` |
| PETSc (opcional) | `petsc-openmpi-devel` | `libpetsc-real-dev` | `petsc` | `petsc-devel` |
| MPI | `openmpi openmpi-devel` | `openmpi-bin libopenmpi-dev` | `openmpi` | `openmpi4-devel` |
| scotch | `scotch-devel ptscotch-openmpi-devel` | `libscotch-dev libptscotch-dev` | `scotch` | `scotch-devel ptscotch-openmpi4-devel` |
| metis 64 bits | `metis64-devel` | `libmetis-dev` (¿32 bits?) | `metis` (¿?) | `metis-devel` (¿?) |
| FFTW | `fftw-devel` | `libfftw3-dev` | `fftw` | `fftw3-devel` |

Notas por distro:

- **Fedora:** MPI no queda en el PATH. Antes de cualquier etapa:
  `export PATH=/usr/lib64/openmpi/bin:$PATH` (o `module load mpi/openmpi`).
  Los paquetes `-mpich` existen, pero el plan usa OpenMPI.
- **Debian/Ubuntu:** `mpicc` y `mpirun` quedan en el PATH vía alternatives. Las
  cabeceras de scotch van a `/usr/include/scotch`.
- **Arch:** un solo paquete `scotch` incluye ptscotch.
- **macOS:** no soportado por este script (OpenFOAM no se construye de forma
  fiable en macOS nativo). Usar Linux, WSL2 o contenedor.
- **Windows:** solo vía WSL2 con una de las distribuciones de arriba.

### Pendiente de confirmar en cualquier distro

1. **Ancho de índice de metis.** Compilamos con `WM_LABEL_SIZE=64`; si el paquete
   de metis usa `idx_t` de 32 bits, `metisDecomp` convierte pero hay que
   comprobarlo en la cabecera (`IDXTYPEWIDTH` en `metis.h`).
2. **Layout de scotch/ptscotch.** `SCOTCH_VERSION=scotch-system` espera
   `SCOTCH_ARCH_PATH` con `include/` y `lib/`; Fedora separa ptscotch en
   `/usr/include/openmpi-x86_64` y `/usr/lib64/openmpi/lib`. Se resuelve con
   `etc/prefs.sh` del árbol una vez instalados los paquetes.

## Recursos

- Disco: ~10 GB para fuente y objetos de `src/` (el script aborta con menos).
- RAM: 2 GB por job de compilación como referencia.
- Tiempo: horas para `src/` completo en 8 núcleos.

## Variante conda (prevista)

Toolchain aislado (gcc, openmpi, flex, zlib, scotch, fftw desde conda-forge),
útil para fijar un gcc más antiguo que el del sistema. Cada variante usaría su
propio `FOAM_TREE` y el mismo `WM_OPTIONS`. Aún no implementada.

## `configure`: sistema o fuente

`make configure` (`scripts/configure.sh`) decide por dependencia entre la copia
del sistema y compilarla desde fuente, y guarda el resultado en `$BUILD_ROOT/build.conf`
(ignorado por git). Comprueba lo que el build necesita, no solo que exista:
scotch y metis deben tener enteros de 64 bits, preCICE 3.5 necesita Boost ≥ 1.83
con su CMake config, Eigen ≥ 3.4, libxml2 y PETSc ≥ 3.19.

- `PREFER=source` fuerza todo desde fuente (para releases independientes del SO).
- `WITH_<DEP>=system|source` fuerza una sola: `SCOTCH`, `METIS`, `FFTW`,
  `BOOST`, `EIGEN`, `LIBXML2`, `PETSC`, `PRECICE`.
- Sin `build.conf`, el valor por defecto es compilar desde fuente.
- **MPI** se detecta igual: un Open MPI ≥ 4 con `mpicc` y `mpirun` (en el PATH
  o en las rutas habituales de cada distro). Si no hay, `dep-openmpi.sh` baja
  y compila la 4.1.8 (versión en `versions.conf`). Un `mpicc` de MPICH no
  cuenta. Es la primera dependencia porque ptscotch compila contra ella.
- **preCICE** se detecta con `pkg-config libprecice` (se exige la rama 3.5, la
  del pin). Si no está, `dep-precice.sh` clona el tag de `versions.conf` (3.5.0)
  y lo instala en
  `build/ext/precice`; `common.sh` añade ese prefijo a `PKG_CONFIG_PATH` y
  `LD_LIBRARY_PATH`. El adaptador necesita esa ruta antes de compilarse, por eso
  `dep-precice` es prerrequisito de `plugins` y de `make deps`.
  - **PETSc va activado por defecto**, porque preCICE lo necesita para
    `rbf-global-iterative`. `dep-petsc.sh` lo compila sin Fortran (BLAS/LAPACK
    vía `f2c`) si no hay una copia del sistema compatible con el MPI elegido.
    `PRECICE_PETSC=OFF` desactiva ese mapeo (quedan `nearest-*` y
    `rbf-global-direct`).
  - Boost/Eigen/libxml2 se detectan por separado y, si faltan o son demasiado
    viejos, se compilan en `build/ext/{boost,eigen,libxml2}`.
  - `WITH_PRECICE=system` fuerza la copia del sistema, pero solo se acepta si es
    3.5 y está enlazada con PETSc (con `PRECICE_PETSC=ON`, el valor por
    defecto). `PREFER=source` fuerza compilarla.
- La cadena de herramientas (g++, flex, bison, cmake, make, curl, tar, xz,
  pkg-config) **no** se compila desde fuente: se exige del sistema (`check.sh`).

Resultado en Fedora 44 (2026-12-04): scotch → fuente (32 bits), metis → fuente
(el paquete instala `metis64.h`), fftw → sistema, preCICE → fuente. Con
`PREFER=source`, Boost/Eigen/libxml2/PETSc también se compilan.
