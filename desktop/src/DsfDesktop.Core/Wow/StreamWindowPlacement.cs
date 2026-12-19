using System;
using static DsfDesktop.Wow.Displays;

namespace DsfDesktop.Wow
{
    // One window of one running game. Never replay a placement onto a new client.
    public sealed class StreamWindowPlacement
    {
        readonly IntPtr handle;
        readonly int pid;
        readonly DateTime started;
        readonly RECT original, screen;
        readonly string home;
        RECT? applied;

        public StreamWindowPlacement(IntPtr handle, int pid, DateTime started, RECT original, RECT screen, string home)
        {
            this.handle = handle; this.pid = pid; this.started = started;
            this.original = original; this.screen = screen; this.home = home;
        }

        public bool Matches(IntPtr window, int process, DateTime start) =>
            handle == window && pid == process && started == start;

        public void Fit(RECT client, RECT target, Func<RECT, bool> place)
        {
            if (applied.HasValue && applied.Value.Equals(target)) return;
            if (client.Equals(target) || place(target)) applied = target;
        }

        public RECT? RestoreTarget(RECT current, RECT? restoredScreen)
        {
            if (!applied.HasValue || !restoredScreen.HasValue) return null;
            var last = applied.Value;
            applied = null;
            // Windows can translate the window when a virtual display goes
            // away. Do not undo a player's resize after control returned.
            if (current.W != last.W || current.H != last.H) return null;
            if (restoredScreen.Value.Equals(screen) && last.Equals(screen) && !current.Equals(last)) return null;
            var target = Translate(original, screen, restoredScreen.Value);
            return current.Equals(target) ? null : target;
        }

        public void Restore()
        {
            var current = WowInput.ClientOnScreen(handle);
            if (!current.HasValue) return;
            var target = RestoreTarget(current.Value, MonitorRect(home) ?? MonitorRect(MonitorOf(handle)));
            if (target.HasValue && !PlaceClient(handle, target.Value))
                Log.I("WoW window: could not restore the previous client rectangle");
        }
    }
}
