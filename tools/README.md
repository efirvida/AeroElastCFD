## `build-minimal-openfoam.sh` — a reduced OpenFOAM for these plugins

```sh
tools/build-minimal-openfoam.sh                 # clone + src + apps + plugins + tarball
tools/build-minimal-openfoam.sh --list-apps     # the application set, one per line
FOAM_TAG=OpenFOAM-v2506 DEV_ONLY=1 tools/build-minimal-openfoam.sh
tools/build-minimal-openfoam.sh check           # tools, free space, ABI collision
tools/build-minimal-openfoam.sh clean
```

Builds only what the five plugins and the validation cases actually load: the
whole of `src/` (wmake does not resolve inter-library dependencies, so the
hand-picked closure is a distribution target, not a compile order) plus the
~20 applications the cases invoke. Stages are individually addressable and the
run is logged to `build-minimal-openfoam.log`. 

The `tarball` stage packages the result as a GPL-3.0 binary distribution with
`LICENSE`, `NOTICE` (trademark: the tree is not "OpenFOAM") and `SOURCE.txt`
pinning the upstream commit. Distinct from the plugins' own `Allwmake`: it
builds the base, then builds this repository against it and fails on any
undefined symbol.

 ## Where the domain tools live
 
