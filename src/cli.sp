# Public CLI facade: typed exit statuses, console streams, and TTY prompts.
import native;
import os;

pub type Exit {
    cases {
        Success;
        Failure;
        Usage;
        Status { pub field code: Int; }
    }
}

pub fn exit_code(exit: Exit) -> Int {
    match exit {
        Exit.Success {} => 0,
        Exit.Failure {} => 1,
        Exit.Usage {} => 2,
        Exit.Status { code: let n } => n,
    }
}

pub type WriteResult {
    cases {
        Written;
        Failed;
    }
}

pub fn print(text: Str) ~> WriteResult {
    if native.text(false, text) { WriteResult.Written {} } else { WriteResult.Failed {} }
}

pub type TextInput {
    cases {
        Ready { pub field value: Str; }
        End;
        Failure;
    }
}

## The host distinguishes an empty submitted line from EOF and from failure.
pub fn prompt(label: Str, fallback: Str) ~> TextInput {
    match native.terminal(label) {
        List[Str].Empty {} => TextInput.Failure {},
        List[Str].Item { value: let tag, rest: let rest } => match rest {
            List[Str].Empty {} => if tag == "end" { TextInput.End {} } else { TextInput.Failure {} },
            List[Str].Item { value: let text, ... } => TextInput.Ready { value: if text == "" { fallback } else { text } },
        },
    }
}

pub fn error(text: Str) ~> Bool { native.text(true, text) }
pub fn number(stderr: Bool, n: Int) ~> Bool { native.integer(stderr, n) }
pub fn write(stderr: Bool, bytes: List[os.Byte]) ~> Bool { native.write(stderr, bytes) }
