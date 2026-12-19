import os;

pub fn argv() ~> List[Str];
pub fn terminal(label: Str) ~> List[Str];
pub fn text(stderr: Bool, value: Str) ~> Bool;
pub fn integer(stderr: Bool, value: Int) ~> Bool;
pub fn write(stderr: Bool, value: List[os.Byte]) ~> Bool;

pub fn open(path: Str) ~> HostHandle;
pub fn read(input: HostHandle) ~> HandleResult[List[os.Byte]];
pub fn close(input: HostHandle) ~> HandleResult[Unit];

pub fn capture(tool: Str, args: List[Str], input: List[os.Byte]) ~> Int;
pub fn sleep(milliseconds: Int) ~> Int;
pub fn wait_any() ~> Int;
pub fn cancel(key: Int) ~> Bool;
pub fn denied() ~> Bool;
pub fn available() ~> Bool;
pub fn started() ~> Bool;
pub fn result() ~> Int;
pub fn written() ~> Bool;
pub fn bytes(stderr: Bool) ~> List[os.Byte];
pub fn truncated(stderr: Bool) ~> Bool;
pub fn eof(stderr: Bool) ~> Bool;
pub fn finish() ~> Unit;
