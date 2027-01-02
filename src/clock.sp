# Public cancellable timer facade built on top of the shared `jobs` task driver.
import jobs;
import task;

## A cancelled delay releases its worker before the winning task resumes.
pub fn after(milliseconds: Int) -> task.Task[jobs.Request, jobs.Reply, Bool] {
    jobs.delay(milliseconds)
}
