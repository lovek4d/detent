# detent
A simpler macOS mouse utility that just works


## Development

Needs macOS 14 and Swift 6. The pure parts, `ScrollCore` and `detent-replay`, also build on Linux.

```sh
swift test
```

### Record a mouse

Quit Scroll Reverser, Mac Mouse Fix and anything else that changes scrolling first, or the recording holds their changes.

```sh
swift run detent-record --check
swift run detent-record slow
```

It logs every scroll event to `recordings/` until Ctrl-C and changes none of them. The app you run it from, such as Terminal, needs Input Monitoring in System Settings > Privacy & Security. Recordings are ignored by git and leave out serial numbers.

### Replay a recording

```sh
swift run detent-replay recordings/slow-*.jsonl
swift run detent-replay recordings/slow-*.jsonl --tau0 35 --csv slow.csv
```

It prints how far the page trails the wheel and how long it takes to stop, for the plain and the squared curve. `--help` lists every option.
