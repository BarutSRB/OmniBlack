#!/usr/sbin/dtrace -s
#pragma D option quiet

/*
 * trace_transactions.d
 * Tracks live SkyLight transaction commit latency and window transforms.
 */

dtrace:::BEGIN
{
    printf("%-20s %-8s %-16s %-10s %s\n", "TIME_US", "PID", "PROCESS", "LATENCY_US", "TRANSACTION_EVENT");
}

pid$target:SkyLight:SLSTransactionCommit:entry
{
    self->commit_start = timestamp;
    self->sync = arg1;
}

pid$target:SkyLight:SLSTransactionCommit:return
/self->commit_start/
{
    this->elapsed = (timestamp - self->commit_start) / 1000;
    printf("%-20llu %-8d %-16s %-10llu SLSTransactionCommit(sync=%d)\n",
           timestamp / 1000, pid, execname, this->elapsed, self->sync);
    self->commit_start = 0;
}

pid$target:SkyLight:SLSSetWindowTransform:entry
{
    /* arg0: txn, arg1: wid, arg2: flags, arg3: reserved, arg4: CGAffineTransform* */
    printf("%-20llu %-8d %-16s %-10s SLSSetWindowTransform(wid=%u, flags=0x%x)\n",
           timestamp / 1000, pid, execname, "-", arg1, arg2);
}
