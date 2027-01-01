# tributaries-camera

A [Tributaries](https://github.com/nklein/tributaries-proto) source in Swift that finds
people with a camera. Each instance uses one camera, and emits the (x, y) of the center
of each person's head. It shows the camera's picture with a dot and an ID on each head.

| Factory | Kind | Input | Output |
|---|---|---|---|
| `camera` | source | none | single/2: (x, y) per head |

The origin is at the top left, y goes down, and the picture's longer side spans 0 to 1,
as in the other components. So from a 16:9 camera, x is 0 to 1 and y is 0 to 0.5625.

Make as many instances as you like, each with its own camera. A camera is on only
while its instance is running.

## Running it

```sh
swift run tributaries-camera --list-cameras
swift run tributaries-camera --registry localhost:5700
```

The first instance you start makes macOS ask whether the terminal may use the camera.

Then, in tributaries-ctrl's REPL:

```ts
const registry = new Registry(":5700")
await registry.start()
const [cam, plot] = await registry.createInstances(["camera", "plot"], 90)
await plot.connect(cam)
await cam.configure({ camera: "FaceTime HD Camera", mirror: true })
await plot.start()
await cam.start()
```

## Configuration

| Setting | Default | |
|---|---|---|
| `camera` | `""` | Name or unique ID; empty for the system's default. One that isn't attached is refused, with a list of those that are. |
| `mirror` | `false` | Flip left and right, in the picture and the output. Use it when people watch a screen beside the camera, so that they move the same way as what they see. |
| `min_confidence` | 0.3 | How sure the detection must be of a face, or of a body's eye, ear, or nose, to use it. |
| `hold_s` | 0.5 | How long a hidden head stays where it was last seen, in seconds. |
| `behind_s` | 3 | How long someone is kept while hidden behind someone else, in seconds. |
| `rate_hz` | 60 | The most frames per second to emit. There's never more than one per camera frame. |

## Not done yet

- **Turned away and close.** Heads are found by their faces, and otherwise by body
  pose, which needs to see about waist up. Someone close who looks away can be lost.
- **Phantoms.** In a crowd, body pose can take something else, such as a pair of gloves,
  for a head.
- **Tracking that can't go wrong.** People who cross should keep their IDs, by how they
  were moving and by the colors of their clothes. Two people dressed alike who stop or
  turn back while one hides the other can still swap.
- **Hands and fingertips.** Only heads are found so far.
- **Capture times.** Output frames are stamped with when they were emitted, not when
  the camera captured them, until tributaries-swift-kit has a way to say.
- **iPhone and iPad.** The library builds for them, but hasn't been run on one.

## Testing

```sh
swift test
```

The tests don't turn a camera on. To try the detection on a picture of people, set
`CAMERA_TEST_PHOTO` to its path, and `CAMERA_TEST_IMAGES` to a directory to save
what the view draws.
