# Figurerna

`soldier.glb` byggs av `tools/build_soldier.js` från två gratispaket av Quaternius, båda med licensen CC0 (fria att använda utan villkor):

- Universal Base Characters [Standard]: kroppen, ögonen, kort hår, skägg och ögonbryn. https://quaternius.itch.io/universal-base-characters
- Universal Animation Library [Standard]: animationerna. https://quaternius.itch.io/universal-animation-library

Zip-filerna ligger i `_src/`, som inte checkas in. Texturerna skalas först ner till 1024 px (kroppen) och 256 px (ögonen), och sedan körs:

```
node tools/build_soldier.js "<Base Characters/Godot - UE>" "<Unreal-Godot/UAL1_Standard.glb>" <mapp med nedskalade texturer> models/soldier.glb
```

PNG-filerna här bredvid packar Godot ut ur glb-filen när den importeras.

## Vapen (models/weapons/)

Ur Quaternius "Ultimate Gun Pack" (https://quaternius.itch.io/50-lowpoly-guns),
licens CC0 1.0. Filerna är kopierade oförändrade och har bytt namn:

| fil | original |
|---|---|
| ak47.fbx | AssaultRifle_2.fbx |
| m4a1.fbx | AssaultRifle2_1.fbx |
| glock.fbx | Pistol_5.fbx |
| usp.fbx | Pistol_6.fbx |
| silencer_m4.fbx | Silencer_1.fbx |
| silencer_usp.fbx | Silencer_3.fbx |
| knife.fbx | Bayonet.fbx |

weapon_models.gd skalar dem till verklig längd och byter deras material
(vertexfärger) mot vanliga material med samma färger, så att webbversionen
inte behöver bygga en egen shader för dem.
