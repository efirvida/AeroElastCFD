# Dependencias de build

Para `tools/build-minimal-openfoam.sh` (OpenFOAM v2606, Int64, DP). No se
descarga `ThirdParty-v2606`: lo que importa viene de paquetes del sistema.

**Estado de verificación.** Solo Fedora está comprobado (`dnf repoquery`,
2026-12-04). Las demás columnas son nombres de paquete por convención de cada
distro, **sin verificar**: confirmar con el gestor antes de darlos por buenos y
corregir esta tabla.

## Qué hace falta y por qué

| Necesidad | Obligatoria | Quién la usa |
|---|---|---|
| g++ ≥ 8 (v2606 es C++14, mínimo 7.5) | sí | todo |
| `git`, `tar`, `xz` | sí | clone, tarball |
| `flex` | sí | analizadores del árbol |
| zlib (cabeceras) | sí | `OpenFOAM` |
| MPI (OpenMPI) con `mpicc` y `mpirun` en PATH | sí | `Pstream`, `decomposePar`, plugins |
| scotch + ptscotch | para `method scotch` | `scotchDecomp`, `ptscotchDecomp` |
| metis (índice de 64 bits) | opcional | `metisDecomp` |
| FFTW3 | solo para ruido futuro | `libAcoustics` (§2.5), `randomProcesses` |
| preCICE | para el adaptador | `precice-openfoam-adapter` |

Sin scotch/metis el build **no falla**: `have_scotch`/`have_metis` omiten esas
librerías y el síntoma aparece después, en `decomposePar`.

No hacen falta: KaHIP, CGAL/boost (solo `foamyHexMesh`), ADIOS2, hypre, petsc,
zoltan, VTK, ParaView, ccmio, mgridgen.

## Paquetes por distribución

| | Fedora (verificado) | Debian / Ubuntu | Arch | openSUSE |
|---|---|---|---|---|
| toolchain | `gcc-c++ flex git tar xz` | `build-essential flex git xz-utils` | `base-devel flex git` | `gcc-c++ flex git xz` |
| zlib | `zlib-devel` | `zlib1g-dev` | `zlib` | `zlib-devel` |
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

`make configure` (`scripts/configure.sh`) decide por dependencia (scotch,
metis, fftw) entre la copia del sistema y compilarla desde fuente, y guarda el
resultado en `build.conf` (ignorado por git). Comprueba lo que el build
necesita, no solo que exista: scotch y metis deben tener enteros de 64 bits, y
los paquetes de las distros suelen ser de 32.

- `PREFER=source` fuerza todo desde fuente (para releases independientes del SO).
- `WITH_SCOTCH|WITH_METIS|WITH_FFTW=system|source` fuerza una sola.
- Sin `build.conf`, el valor por defecto es compilar desde fuente.
- **MPI** se detecta igual: un Open MPI ≥ 4 con `mpicc` y `mpirun` (en el PATH
  o en las rutas habituales de cada distro). Si no hay, `dep-openmpi.sh` baja
  y compila la 4.1.8 (versión en `versions.conf`). Un `mpicc` de MPICH no
  cuenta. Es la primera dependencia porque ptscotch compila contra ella.
- La cadena de herramientas (g++, flex, bison, cmake, make, curl) **no** se
  compila desde fuente: se exige del sistema (`check.sh`).

Resultado en Fedora 44 (2026-12-04): scotch → fuente (32 bits), metis → fuente
(el paquete instala `metis64.h`), fftw → sistema.
