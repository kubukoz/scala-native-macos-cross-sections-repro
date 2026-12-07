# Scala Native 0.5.13: cross-building on macOS for Linux breaks GC roots

When a **macOS host** builds a Scala Native **0.5.13** program for **Linux**, the program crashes. The same build on a Linux host works, and so does 0.5.12 on either host.

The cause is that 0.5.13 picks the names of its static data sections from the **build host's** OS instead of the target's. A Linux binary built on a Mac stores its data in Mach-O-named sections (`__DATA,__sn_globals` and friends). The Linux runtime then can't find that data, so the GC doesn't see global objects as roots and frees them while they're still in use.

## Run it

You need macOS, [scala-cli](https://scala-cli.virtuslab.org), [zig](https://ziglang.org) 0.16 and Docker. `objdump` comes with the Xcode command-line tools.

```sh
./run.sh            # or: ZIG=/path/to/zig ./run.sh
```

The script:

1. builds [`repro.scala`](repro.scala) for aarch64-linux with Scala Native 0.5.12 and 0.5.13, on this Mac and on a Linux host (Docker), using the same scala-cli and zig toolchain in both places;
2. prints each binary's static sections;
3. runs each binary three times under `docker --platform linux/arm64`.

`repro.scala` has no dependencies. It keeps 10,000 strings in a top-level `object`, makes enough garbage to force many collections, and then checks the strings are still intact.

## Result

```
### out/mac-host-0.5.12
  run 1: OK: all entries intact (sink=400000)
  run 2: OK: all entries intact (sink=400000)
  run 3: OK: all entries intact (sink=400000)

### out/mac-host-0.5.13
static sections (name, size):
  __DATA,__sn_strings 00022ba8
  __DATA,__sn_classinfo 00020628
  __DATA,__sn_classlist 00001cd0
  __DATA,__sn_globals 00000848
  sn_strings 00000008
  sn_classinfo 00000008
  sn_global_objects 00000008
  sn_classlist 00000008
  run 1: ScalaNative Fatal Error: Failed to throw exception, not found a valid catch handler for exception when unwinding execution stack.
  run 2: ScalaNative Fatal Error: Failed to throw exception, not found a valid catch handler for exception when unwinding execution stack.
  run 3: ScalaNative Fatal Error: Failed to throw exception, not found a valid catch handler for exception when unwinding execution stack.

### out/linux-host-0.5.12
  run 1: OK: all entries intact (sink=400000)
  run 2: OK: all entries intact (sink=400000)
  run 3: OK: all entries intact (sink=400000)

### out/linux-host-0.5.13
static sections (name, size):
  sn_strings 00022978
  sn_classinfo 00020630
  sn_classlist 00001cd8
  sn_global_objects 00000850
  run 1: OK: all entries intact (sink=400000)
  run 2: OK: all entries intact (sink=400000)
  run 3: OK: all entries intact (sink=400000)
```

In the Mac-built 0.5.13 binary, the real data sits in the `__DATA,__sn_*` sections, and the ELF `sn_*` sections hold only 8-byte placeholders. The runtime reads the placeholders.

After the fatal errors, the program usually segfaults too, e.g. in `java.lang.ThreadLocal.get`. In larger apps the failure varies from run to run. A cats-effect + http4s-ember server segfaulted in the epoll worker loop, spun at 100% CPU, or never answered a request.

## Cause

[`GlobalSections`](https://github.com/scala-native/scala-native/blob/v0.5.13/tools/src/main/scala/scala/scalanative/codegen/GlobalSections.scala) is new in 0.5.13. It names each section according to `config.targetsApple`:

```scala
def llvmName(config: build.Config): String =
  if (config.targetsApple) s"__DATA,$machOName"
  else if (config.targetsWindows) s"$coffName$$M"
  else name
```

[`Config.targetsApple`](https://github.com/scala-native/scala-native/blob/v0.5.13/tools/src/main/scala/scala/scalanative/build/Config.scala) falls back to the **build host** when no target triple is set:

```scala
private[scalanative] lazy val targetsApple: Boolean =
  compilerConfig.targetTriple.fold(Platform.isMac) { customTriple => ... }
```

The other `targets*` flags in `Config` work the same way. `LinktimeInfo.target.*`, on the other hand, uses the triple detected from `clang --version`, which correctly says Linux. So within one build the codegen thinks the target is Apple while the linktime info says Linux.

The Linux runtime finds these sections through the linker-generated `__start_sn_*` / `__stop_sn_*` symbols. Those exist only for the ELF names, so they cover only the empty placeholders.

Before 0.5.13, the host-based fallback only affected things like `.dylib` vs `.so` and some linker flags, so cross-building from macOS still worked.

## Not the cause

The Linux-host build in `run.sh` uses the same zig version and the same flags (see [`zig-wrappers.sh`](zig-wrappers.sh)), and it works. That rules out:

- **zig itself**;
- **`-fno-exceptions -funwind-tables`**, which is needed only because zig has no libgcc and 0.5.13 otherwise fails to link with `undefined symbol: __gcc_personality_v0` ([scala-native#5465](https://github.com/scala-native/scala-native/issues/5465)).

A native build with stock clang (Debian clang 19) on a Linux host is also fine.

## Workaround

With sbt, setting an explicit triple should avoid the bug, because `targetsApple` then follows the triple instead of the host:

```scala
nativeConfig ~= (_.withTargetTriple("aarch64-unknown-linux-gnu"))
```

scala-cli has no option for the target triple. With scala-cli, either build on a Linux host or stay on 0.5.12.

## Environment

- Host: macOS on Apple Silicon. Target: aarch64-linux-gnu.
- Scala 3.8.3, Scala Native 0.5.12 / 0.5.13, scala-cli 1.16.0 on the Mac and 1.19.0 in the Linux container, zig 0.16.0.
