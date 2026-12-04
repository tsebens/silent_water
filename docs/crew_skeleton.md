# Crew skeleton

The shared skeleton of the hard suit (`tools/cadkit/scenes/hard_suit.py`, `skeleton()`; arc #1913). The standard dive suit and the crew body follow it, so an animation made for one plays on the others. All bones are in the asset's own frame (metres in the GLB): feet on Y=0, front toward +Z, left is -X.

## Bones

Parents come first. Every bone has an identity rotation at rest; a bone's node sits at its head.

| Bone | Parent | Head (rest, mm) |
| --- | --- | --- |
| `root` | none | feet, (0, 0, 0) |
| `hips` | `root` | pelvis (0, 1000, 0) |
| `spine` | `hips` | waist (0, 1060, 0) |
| `chest` | `spine` | (0, 1250, 0) |
| `neck` | `chest` | (0, 1640, 0) |
| `head` | `neck` | (0, 1740, 0); tail at the helmet top |
| `backpack` | `chest` | middle of the pack, behind the torso |
| `shoulder_L/R` | `chest` | base of the neck, out to the shoulder joint |
| `upper_arm_L/R` | `shoulder_*` | shoulder joint (arm tilted out 9 degrees at rest) |
| `forearm_L/R` | `upper_arm_*` | elbow |
| `hand_L/R` | `forearm_*` | wrist (one bone for palm, fingers and thumb) |
| `thigh_L/R` | `hips` | hip |
| `shin_L/R` | `thigh_*` | knee |
| `foot_L/R` | `shin_*` | ankle; tail at the toe |

A suit without hands or a backpack may leave those bones out; the rest keep their names and parents.

## Rest pose

Standing, arms slightly away from the body (9 degrees about Z), legs straight, hands open. The rest pose of the skin equals the static mesh; the build checks this.

## Binding rule

- Each rigid segment (shell, plate, helmet, boot, hand, band, hose) is bound `Rigid` to exactly one bone, weight 1.
- Only the black joint covers blend, between the two bones they span (`Chain`): shoulder (`shoulder`, `upper_arm`), elbow, wrist, hip (`hips`, `thigh`), knee and ankle.
- A bone moves only the segments bound to it, its children's, and the covers at its joints.
- No vertex has more than four influences, weights sum to 1, and a vertex lies within 480 mm of each bone it is bound to.
