//> using scala 3.8.3
//> using platform scala-native

// A module-level object whose contents are reachable ONLY through the module
// instance, i.e. through the global slot Scala Native keeps for `Registry`.
// The GC must treat that slot as a root. If it doesn't, the first collections
// free the instance (and the array behind it), and later allocations reuse
// the memory.
object Registry {
  val entries: Array[String] = Array.tabulate(10000)(i => s"entry-$i")
}

object Main {
  def main(args: Array[String]): Unit = {
    println(s"initialised ${Registry.entries.length} entries")

    // Churn the heap: lots of short-lived garbage, so the GC runs many times and
    // reuses whatever it wrongly considered free.
    var sink = 0L
    for (round <- 1 to 200) {
      val garbage = Array.fill(2000)(new Array[Long](64))
      sink += garbage.length
      if (round % 50 == 0) System.gc()
    }

    val broken = Registry.entries.indices.count(i => Registry.entries(i) != s"entry-$i")
    if (broken == 0) println(s"OK: all entries intact (sink=$sink)")
    else {
      println(s"CORRUPTED: $broken of ${Registry.entries.length} entries changed")
      sys.exit(1)
    }
  }
}
