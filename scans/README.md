# Yard scans

Drop iPhone LiDAR exports here: USDZ (textured mesh), plus PLY or LAS (point cloud) if the app offers it.
Garden OS uses them for the 3D yard view and for shade calculations from the real geometry of the house, fence and trees.

Large scan files are stored with Git LFS (see `.gitattributes`). Run `git lfs install` once on any machine that clones this repo.

Suggested names: `backyard-YYYY-MM-DD.usdz`, `side-yard-YYYY-MM-DD.usdz`, `trees-photo-YYYY-MM-DD.usdz`.
