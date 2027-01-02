# Public subprocess facade built on top of the shared `jobs` task driver.
import jobs;
import os;
import task;

## Construct a command without resolving a program or asking for permission.
pub fn command(tool: Str, args: List[Str], input: List[os.Byte]) -> jobs.Command {
    jobs.Command { tool: tool, args: args, input: input }
}

## Submit only when the surrounding plan runs.
pub fn capture(cmd: jobs.Command) -> task.Task[jobs.Request, jobs.Reply, jobs.Outcome] {
    jobs.capture(cmd)
}

## Drive the same plan immediately on this instance.
pub fn run(cmd: jobs.Command) ~> jobs.Outcome {
    jobs.execute[jobs.Outcome](capture(cmd))
}
