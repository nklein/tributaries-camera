# tributaries-camera

A Tributaries source in Swift: finds people's heads, hands, or fingertips
with a camera. The
`CameraComponent` library is for the shared app (tributaries-app); the
`tributaries-camera` executable shows each instance in a window of its own. See
`README.md` for running it.

The first part of this file covers this project. The second part,
"Building a Tributaries component", is copied unchanged from
`templates/component/CLAUDE.md` in the protocol repo,
<https://github.com/nklein/tributaries-proto>: the protocol rules every component
must follow. When the two disagree, the `.proto` files win; point out the conflict.

Use SwiftPM, not an Xcode project: `swift build`, `swift test`, and
`swift run tributaries-camera --registry localhost:5700`. The protocol plumbing is
`TributariesKit`, from <https://github.com/nklein/tributaries-swift-kit> (its `develop`
branch). To pick up kit changes, run `swift package update tributaries-swift-kit`.

## Layout

```
Sources/
  CameraCore/            no camera, no UI, and no gRPC, so it's all testable
    Geometry.swift       Vision's coordinates to the unit square; mirroring
    Head.swift           a head's center from its joints or its face; combining the two
    Hand.swift           a hand's palm and fingertips, and the fingertips' IDs
    Tracker.swift        lasting IDs: expected motion, looks, and who's hidden behind whom
    Assignment.swift     the cheapest way to pair tracks with sightings
    Clothing.swift       where a head's clothing shows, and its shares of each color
    CameraChoice.swift   picking a camera by name or ID
  CameraComponent/       the library, for macOS and iOS
    Component.swift      makeCameraSpec(surfaces:), its schema, and CameraSource
    Cameras.swift        the cameras attached now
    Capture.swift        one AVCaptureSession: permission, unplugging, and frames
    HeadDetector.swift   Vision's face detection and body pose
    HandDetector.swift   Vision's hand pose
    Colors.swift         reading colors from a frame
    CameraView.swift     the picture with the dots on it
  CameraApp/             the executable, macOS only
    main.swift           command line, logging, and the app without a bundle
Tests/                   one directory per target
```

## Rules

### Components never see gRPC or protobuf

Nothing here imports `GRPCCore`, `GRPCNIOTransportHTTP2`, or the generated
`Nklein_TributariesProto_*` modules: that's all in `TributariesKit`. `CameraCore`
imports neither the kit nor any Apple framework.

### Surfaces, not windows

Each instance shows its view with `surfaces.show(...)` as a `.content` surface and
removes it on exit. `CameraComponent` uses no AppKit or UIKit, so it builds for iOS:
check with `xcodebuild -scheme CameraComponent -destination 'generic/platform=iOS' build`.

### Threads

- `Capture` opens and closes its session on its `control` queue. Kit calls only
  dispatch to it, so they return promptly.
- Detection and tracking run on its `frames` queue, one frame at a time. Frames that
  arrive meanwhile are dropped, never queued.
- `advance` only hands over the latest detection, once, and returns nil until the
  next. Nil emits nothing: a camera that's off isn't the same as one that sees nobody,
  which is an empty frame.

### The picture is the frame that was detected

The view draws each frame's own picture, not a live preview layer, so the dots line up
with it. Pictures are made only while a view is showing.

### Faces first, then bodies

Body pose alone fails up close: in crops of a group photo framed chest up or closer, it
found 5 of 162 heads, and face detection found all of them. Body pose is there for
heads turned away. `Face.head` is shifted to agree with the joints' center, so that a
head doesn't jump when the two trade off.

### Tracking

- Distances are measured in the thing's own size, and matched by their squares: plain
  distances add up to the same whether or not two people on a line crossed.
- Someone hidden behind another moves along with them, or else they'd have been seen.
- Clothing colors aren't read while anyone is near enough to be in the way. If two
  people come apart wearing each other's colors, `undoSwaps` gives them their IDs back.
- Tune it with the simulated crossings in `TrackerTests`, over many seeds. They don't
  say how it does on real video.

### Fingertips belong to hands

Only palms are tracked. A fingertip's ID is its hand's ID and the finger's name, so
fingertips can't be swapped one by one. Which hand looks left or right is only a weak
hint to the tracker, since Vision mistakes it often.

### Cameras and tests

Tests never start an instance, since that turns a camera on and may ask for permission.
They hand pixel buffers to `CameraSource.process` instead.

---

# Building a Tributaries component

This project is a **Tributaries component**: a small program that takes in and/or emits streams of numbers over gRPC. The protocol is defined in the `tributaries-proto` module (`buf.build/nklein/tributaries-proto`, package `tributaries.v1`). Generate code from those `.proto` files; never hand-write message types or edit the generated code.

The `.proto` files and their comments are the source of truth. If anything here disagrees with them, follow the `.proto` files and point out the conflict.

## What to implement

A component has three gRPC services to serve and one to call.

1. **`FactoryService`** (serve one per port)
   - A process may host several factories, such as a library of adapter types, behind one `FactoryService`. Every request carries `factory_name`, matching a `FactoryInfo.name`. Route by it, and answer unknown names with `NOT_FOUND`. Even a process with one factory must check it.
   - Factory names must be unique within the process.
   - `Describe` returns the named factory's `FactoryInfo`: name, description, `max_instances` (omit for unbounded), `input` port (omit for sources), `output` port (omit for sinks), and `upstreams` bounds (omit for the default: one if there is an input, zero otherwise).
   - `CreateInstance` creates an instance in the paused state and returns its `instance_id`, `control_endpoint`, and `data_endpoint` (empty for sinks).

2. **Registration** (call, don't serve)
   - At startup, after `FactoryService` is listening, call `RegistryService.RegisterFactory` on the control plane once per factory, each with its own `FactoryInfo` and the same factory endpoint. Keep each returned `factory_id`.
   - On clean shutdown, call `UnregisterFactory` for each factory, then exit every instance.
   - Take the control plane's endpoint as configuration, such as a command-line flag or an environment variable. Don't hard-code it.

3. **`InstanceService`** (serve)
   Choose one layout and keep it consistent:
   - **Shared:** one server for all instances, routing each call by `instance_id`. `control_endpoint` is the same for every instance.
   - **Per instance:** one server (one port) per instance, each with its own `control_endpoint`.
   Instance IDs must be unique across every factory that shares the endpoint. Either way, check `instance_id` on every call, and answer unknown IDs with `NOT_FOUND`.

4. **`StreamService`** (serve, if the component has an output)
   - `Subscribe` streams this instance's output frames to one subscriber until it disconnects or the instance exits. Any number of subscribers may be connected at once.
   - Keep a record of each open stream, for `GetStatus`: the request's `subscriber_instance_id`, the peer address gRPC reports, and when it started. Remove it when the stream ends.
   - Send the response headers (initial metadata) as soon as the stream is accepted, before the first frame. A subscriber counts as connected once headers arrive, so a paused instance, which sends no frames, still shows its subscribers as `CONNECTED`.
   - When this instance subscribes to its own upstreams, set `subscriber_instance_id` to its own ID. Report an upstream as `CONNECTED` once its response headers arrive.
   - The shared-versus-per-instance choice applies here too. `data_endpoint` may equal `control_endpoint`.

## Instance behaviour

- **States:** an instance starts `PAUSED`. `Start` sets it to `RUNNING`, `Pause` sets it back to `PAUSED`, and `Exit` sets it to `EXITING` and then removes it. Calls that don't change the state, such as `Start` while running, succeed and do nothing.
- **`Reset`** clears internal state (for example, oscillator phases or filter history) without changing the run state.
- **`Connect`** replaces the *entire* upstream list. Cancel subscriptions to upstreams that are no longer listed, and subscribe to new ones. An empty list disconnects. Reject a list whose length is outside the `upstreams` bounds, or whose `Upstream.port` doesn't match this component's `input` port, with `INVALID_ARGUMENT`.
- **`Configure`** takes a JSON object that replaces the *entire* configuration; omitted fields revert to defaults. Accept it in any state except `EXITING`, and apply it while running without restarting, such as at the start of the next compute step. Parse and validate it before changing anything; reject invalid JSON, or configuration that fails the component's own schema, with `INVALID_ARGUMENT`, leaving the old configuration in place.
- **`GetStatus`** reports the run state; each upstream from the last `Connect`, in order, with whether its subscription is `CONNECTED` or `CONNECTING` (including waiting to retry) and when its last frame arrived; the entry count of the last output frame; and every open subscriber stream.
- **`GetConfiguration`** returns the configuration in effect, as a JSON object with defaults filled in, so that a UI can show it and send it back edited.
- **`configuration_schema`:** if the component has settings, publish a JSON Schema for them in `FactoryInfo`, with `minimum`, `maximum`, `enum`, `default`, and `description` where they apply. Keep it in sync with what `Configure` accepts.
- **`Exit`** responds first, then ends the instance's subscriber streams, cancels its upstream subscriptions, and frees its resources.
- **`max_instances`:** refuse a `CreateInstance` that would exceed it with `RESOURCE_EXHAUSTED`.
- **While paused:** emit no frames. Keep upstream subscriptions open, and keep only the latest input frame, so that work resumes on fresh data.
- If an upstream stream fails, keep the last input you received and retry with backoff. A failed or silent upstream is **not** the same as an empty frame.

## Frames

Every frame must satisfy the following:

- **Complete snapshot.** A frame lists every entry that exists *now*. An ID that is missing from a frame is gone. Never send partial or delta frames.
- **`payload` is always set**, even when the list is empty. An empty list means "nothing is there", such as a distance adapter with no one in view.
- **`seq`** increases by one per frame emitted by an instance. **`time`** is when the data was true (for example, the camera capture time), not when the frame was sent.
- **Stable IDs.** Keep an entity's `Key.value` unchanged for as long as it exists. Pass input IDs through unchanged unless the component's purpose is to create new ones.
- **Values:** each entry has exactly `dimension` values, as declared by the port.
- **Pairs:** `KEY_KIND_PAIR_SYMMETRIC` lists each unordered pair once, with `a.value <= b.value`, and sets `PairedEntryList.symmetric = true`. `KEY_KIND_PAIR_ASYMMETRIC` lists `(a, b)` and `(b, a)` separately.
- **Self-pairs:** a component that makes pairs from single entities, such as a distance adapter, includes `(a, a)` for each entity, such as a distance of 0. That way one entity alone gives a one-entry frame rather than an empty one, which would say nobody is there.
- **Appearing and disappearing entities:** compare the IDs in consecutive input frames. Create state for new IDs, and delete state for missing ones.
- **Validation:** run a protovalidate library on incoming and outgoing messages when one exists for this language. Drop an invalid incoming frame, log it, and keep the previous one.

## Concurrency: never block, keep only the latest

Use this language's idiomatic tools (threads, tasks, goroutines, async, actors, and so on), but keep this structure:

- **Inputs.** Give each upstream its own receiving task. It writes each frame into a **single-slot "latest" holder** for that upstream, overwriting whatever is there. Never queue input frames.
- **Compute.** The model or adapter loop reads the latest input or inputs, steps forward, and publishes one output frame. It must never wait on the network. A model with its own time step, such as an ODE integrator, runs on its own clock and uses whatever input is latest. A pure adapter may instead run once per new input frame.
- **Outputs.** Give each subscriber its own **single-slot "latest" holder** and its own sending task. Publishing a frame overwrites every subscriber's slot and returns immediately. Each sending task sends whatever is in its slot when the previous send finishes. A slow subscriber skips frames and never slows the compute loop or other subscribers.
- **No unbounded buffers anywhere.** If a buffer can grow, it is a bug.
- Control RPCs (`Start`, `Pause`, `Reset`, `Connect`, `Configure`, `Exit`) must return promptly. Signal the compute loop; don't wait for it to finish a step.
- Use gRPC's non-blocking or async APIs where the language has them. Where it doesn't, isolate blocking calls in their own threads so they can only stall themselves.

## Drawing IDs

A component that draws IDs, such as a visualizer, colors each one as every other
component does, so that an ID looks the same in every window. In HSV, the hue is the
CRC-32 (the zlib and PNG one) of the ID's UTF-8 bytes, mod 360, in degrees; the
saturation is 0.65; and the value is 0.95. Test that `d1` gives `#f28f55`, `w1`
gives `#89f255`, and `w2` gives `#55d8f2`. See "Colors" in the protocol's README.

## Errors

Use standard gRPC status codes: `NOT_FOUND` for an unknown `instance_id`, `INVALID_ARGUMENT` for bad requests or port mismatches, `RESOURCE_EXHAUSTED` for the instance limit, and `FAILED_PRECONDITION` for calls that are invalid in the current state, such as anything except `GetStatus` while `EXITING`. See <https://grpc.io/docs/guides/status-codes/>.

## Done means

- The component registers with a control plane, and `Describe` returns accurate ports and bounds.
- Two subscribers, one of them artificially slow, both receive frames, and the fast one isn't slowed down.
- Entities appear and disappear correctly when IDs come and go, including the transition to an empty frame.
- `Pause`, `Start`, `Reset`, `Connect` (including rewiring while running), `Configure` (including while running), and `Exit` behave as described above.
- `GetStatus` shows an upstream as `CONNECTING` while it's unreachable and `CONNECTED` once it's back, and lists subscribers as they come and go.
