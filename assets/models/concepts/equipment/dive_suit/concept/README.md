# Dive suit: concept art

The crew's **standard dive suit** (#1889, #1904): a modern **slim hybrid**, like an Exosuit. A rigid chest plate and helmet over slimmer articulated limbs of rigid segments with compact rotary joints, close to human proportions. Matte grey powder coat, safety-orange harness straps and accents, black rubberised joints, braided hoses, LED lights on the helmet, and a compact backpack with two pneumatic thruster nozzles at its base for short bursts that spend suit air. Heavy boots keep the diver planted on the seabed. Each crew member is told apart by a **colour band** on the upper arms and a **crew number** on chest, shoulder and helmet. Locked by Tristan on 2026-12-01: round 1's slim hybrid panel shot was "the closest to what I had in mind".

| File | View | Lineage |
| --- | --- | --- |
| `dive_suit_primary.png` | A diver at a lit service panel on a facility wall; a second diver behind | Round 1, slim hybrid, panel shot (the design reference) |
| `dive_suit_turnaround.png` | Front, side and back on a plain background, for modelling | Round 2, painted from the primary |
| `dive_suit_burst.png` | Mid-hop onto a rock ledge on a burst from the backpack | Round 2 |
| `dive_suit_lockers.png` | Suiting up at the suit lockers inside the sub, beside a crew member in coveralls | Round 2 |
| `dive_suit_helmet_backpack.png` | Helmet and backpack close-ups, for modelling | Round 2 |

Generation slips to ignore when modelling: the words FRONT, SIDE and BACK on the turnaround, crew faces in the lockers shot, every suit numbered 07 there, and portholes in the sub (it has none). Generated with the asset pipeline's `google-pro` provider (Gemini). The unchosen style (an armoured drysuit) and round 1's other shots are at commit `5330f6c` (`concepts/dive_suit/`).

The suit's feel is tuned separately in the suit lab (#1890); the model is built with cadkit, on a skeleton shared with the crew's body.
