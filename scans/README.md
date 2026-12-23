# Yard scans

3D scans of the yard, taken with an iPhone's LiDAR sensor and exported as **GLB** (plain binary glTF with the photos inside; not Draco- or meshopt-compressed).
Garden OS draws the newest one on the **Yard → 3D Yard** screen and uses its real shapes (walls, fences, low trees, the patio roof) to work out shade.

- Name each file with the day it was scanned: `exterior-YYYY-MM-DD.glb`. The newest date is the one the app opens with.
- Each scan has its own zero point and no idea which way is north, so it has to be lined up with the satellite photo once. For a scan kept here, that position is saved beside it as `exterior-YYYY-MM-DD.json` (`turnDeg` clockwise seen from above, `eastM` / `northM` in meters from the home point, `linedUp`).
- Everything in this folder is copied into the app when it is built. Scans added from inside the app (**Add Scan…**, or by dragging a `.glb` onto the 3D yard) are kept in the app's own data folder instead and are lined up with **Line Up With Map…**.
- A phone scan only reaches about 20 ft above the ground. Taller trees and the roof peak still need tracing on the Sun Map.

Large scan files are stored with Git LFS (see `.gitattributes`). Run `git lfs install` once on any machine that clones this repo, then `git lfs pull`.
