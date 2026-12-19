import jobs;
import task;

## A cancelled delay releases its worker before the winning task resumes.
pub fn after(milliseconds: Int) -> task.Task[jobs.Request, jobs.Reply, Bool] {
    task.Task.request[jobs.Request, jobs.Reply](jobs.Request.Delay { milliseconds: milliseconds })
}
