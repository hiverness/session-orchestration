# Sourced at the top of the slow suites: waits until this run holds one of TEST_SLOTS machine-wide slots, so parallel
# sessions don't all test at once. CI (its runner is its own machine) takes none.
# A slot is a flock(2) held by a perl child (no flock CLI on macOS), not on an fd of the suite: what a suite starts would
# inherit the fd, and a `sleep 3600` left by a killed run would keep the slot. The child goes within a second of the
# suite's end, however it ends, and the kernel frees the lock.
# shortcut: no queue, a free slot goes to whichever waiter polls first; add one if a run is seen to starve.
if [ -z "${CI:-}" ]; then
  mkdir -p ~/.cache/session-status/test-slots || true
  read -r _ < <(exec perl -MErrno -MFcntl=:flock -e '
    my ($suite, $n, $dir) = @ARGV; my ($slot, $waited); $| = 1;
    $n =~ /^[1-9]\d*$/ or die "TEST_SLOTS=$n: not a number above 0\n";
    until ($slot) {
      for my $i (1 .. $n) {
        open(my $f, ">>", "$dir/$i") or die "$dir/$i: $!\n";
        if (flock($f, LOCK_EX | LOCK_NB)) { $slot = $f; last }
        $!{EWOULDBLOCK} or die "$dir/$i: $!\n";   # an error, not a taken slot: never wait on it
      }
      last if $slot;
      print STDERR "waiting for a test slot: all $n are taken (lsof $dir/*)\n" unless $waited++;
      sleep 1; exit if getppid() != $suite;
    }
    print STDERR "got a test slot after about ${waited}s\n" if $waited;
    print "ok\n"; close STDOUT; close STDERR;   # a pipe on the suite ends with the suite
    sleep 1 while getppid() == $suite;
  ' $$ "${TEST_SLOTS:-3}" ~/.cache/session-status/test-slots </dev/null) || echo "no test slot; going on without one" >&2
fi
