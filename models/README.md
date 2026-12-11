# Figurerna

`soldier.glb` byggs av `tools/build_soldier.js` från två gratispaket av Quaternius, båda med licensen CC0 (fria att använda utan villkor):

- Universal Base Characters [Standard]: kroppen, ögonen, kort hår, skägg och ögonbryn. https://quaternius.itch.io/universal-base-characters
- Universal Animation Library [Standard]: animationerna. https://quaternius.itch.io/universal-animation-library

Zip-filerna ligger i `_src/`, som inte checkas in. Texturerna skalas först ner till 1024 px (kroppen) och 256 px (ögonen), och sedan körs:

```
node tools/build_soldier.js "<Base Characters/Godot - UE>" "<Unreal-Godot/UAL1_Standard.glb>" <mapp med nedskalade texturer> models/soldier.glb
```

PNG-filerna här bredvid packar Godot ut ur glb-filen när den importeras.
