# Public file facade backed by instance-local generational `HostHandle` tokens.
import native;
import os;

## Open an explicitly supplied UTF-8 filename, or standard input for `-`.
pub fn open(path: Str) ~> HostHandle { native.open(path) }

## Only a successful empty read denotes EOF. A stale handle is never EOF.
pub fn read(input: HostHandle) ~> HandleResult[List[os.Byte]] { native.read(input) }

pub fn close(input: HostHandle) ~> HandleResult[Unit] { native.close(input) }
