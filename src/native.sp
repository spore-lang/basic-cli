# Private host boundary (`[platform].host-module = "native"`).
# Never listed in `[platform].exposes`: applications cannot import this module,
# and every signature uses closed ABI types validated by the host provider.
import os;

# 1. Arguments & interactive terminal
pub extern fn argv() ~> List[Str];
pub extern fn terminal(label: Str) ~> List[Str];

# 2. Console output
pub extern fn text(stderr: Bool, value: Str) ~> Bool;
pub extern fn integer(stderr: Bool, value: Int) ~> Bool;
pub extern fn write(stderr: Bool, value: List[os.Byte]) ~> Bool;

# 3. Generational file & stdin handles
pub extern fn open(path: Str) ~> HostHandle;
pub extern fn read(input: HostHandle) ~> HandleResult[List[os.Byte]];
pub extern fn close(input: HostHandle) ~> HandleResult[Unit];

# 4. Cooperative async process & clock jobs
pub extern fn capture(tool: Str, args: List[Str], input: List[os.Byte]) ~> Int;
pub extern fn sleep(milliseconds: Int) ~> Int;
pub extern fn wait_any() ~> Int;
pub extern fn cancel(key: Int) ~> Bool;
pub extern fn denied() ~> Bool;
pub extern fn available() ~> Bool;
pub extern fn started() ~> Bool;
pub extern fn result() ~> Int;
pub extern fn written() ~> Bool;
pub extern fn bytes(stderr: Bool) ~> List[os.Byte];
pub extern fn truncated(stderr: Bool) ~> Bool;
pub extern fn eof(stderr: Bool) ~> Bool;
pub extern fn finish() ~> Unit;
