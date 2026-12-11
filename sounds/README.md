# Ljuden

Spelet letar efter `sounds/<vapen>.wav` för skotten och `sounds/<vapen>_<händelse>.wav` för resten.
Vapnen heter `ak`, `m4`, `glock` och `usp`. Ljuddämpade skott heter `m4_sil` och `usp_sil`.
Händelserna är `reload`, `deploy` (vapnet tas fram), `silencer_on` och `silencer_off`.
Saknas en händelse för ett vapen används `generic_<händelse>.wav` om den finns. Saknas ett skott räknas ett enkelt ljud fram i `weapon.gd`.

Alla skott spelas genom ljudbussen `Skott` (`weapon.gd`, `shot_bus()`), som ger mer bas och ett dovare ljud. Filerna här är orörda.

Fotsteg: `step_<underlag>_1` … `step_<underlag>_5` (`.ogg` eller `.wav`), där underlaget är `concrete`, `wood`, `metal` eller `ladder`. Saknas filerna för ett underlag räknas stegen fram i `footsteps.gd`.

## Fotsteg från Kenney, Impact Sounds (CC0)

Från [kenney.nl/assets/impact-sounds](https://kenney.nl/assets/impact-sounds), CC0 (fritt att använda, namnangivelse inte nödvändig). Bara omdöpta:

| filer | original |
|---|---|
| step_concrete_1–5.ogg | footstep_concrete_000–004.ogg |
| step_wood_1–5.ogg | footstep_wood_000–004.ogg |
| step_metal_1–5.ogg | impactMetal_light_000–004.ogg |
| step_ladder_1–5.ogg | impactMetal_medium_000–004.ogg |

## Från ljudpaketet bigswing_freeaudio (bearbetade)

Ett gratis ljudpaket. Filerna är bearbetade och har bytt namn:

| fil | original i `_src/` |
|---|---|
| ak.wav | ak47_shot_ren.wav |
| ak_reload.wav | ak47_reload_ren.wav |
| m4.wav | m4a1_shot.wav |
| m4_sil.wav | m4a1_shot_silenced.wav |
| m4_reload.wav | m4a1_reload.wav |
| m4_deploy.wav | m4a1_deploy.wav |
| m4_silencer_on.wav | m4a1_silencer_on.wav |
| m4_silencer_off.wav | m4a1_silencer_off.wav |
| glock.wav | glock18_shot.wav |
| glock_reload.wav | glock18_reload.wav |
| usp.wav | usp_shot.wav |
| usp_sil.wav | usp_shot_silenced.wav |
| usp_reload.wav | usp_reload.wav |
| usp_silencer_on.wav | usp_silencer_on.wav |
| usp_silencer_off.wav | usp_silencer_off.wav |
| generic_reload.wav | generic_reload.wav |
