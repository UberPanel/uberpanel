# Remaining bounce-animation review

The nine findings were eight bounce animation references and `sk-bouncedelay`
in `panel/media/css/filemanager.css`. All nine are resolved. Toast compatibility
class names remain intact; their normal enter/leave animation now changes opacity
for 150ms without translation or overshoot. The loading pulse changes opacity only.

Reduced motion makes the loading indicator steady. Toasts retain a finite 1ms
animation rather than `animation: none`: consumers that remove a toast on
`animationend` must still receive their completion callback. This is a narrowly
scoped callback compatibility requirement, not an exception allowing spatial motion.
Unrelated fade and slideBlurred compatibility classes retain their existing timing.

Run `python3 scripts/test-motion-browser.py` with installed Chrome and
websocket-client. Its 26 browser cases cover all six toast positions, both motion
preferences, enter/leave completion, settled opacity and the loading pulse.
The local fixture loads the actual repository stylesheet without a server.

Normal/reduced enter/leave captures were inspected under
`/dev/shm/uberpanel-motion/{normal-enter,reduced-enter,normal-leave,reduced-leave}`.
A fresh Impeccable motion reviewer returned **ship**, scoped to the captured
stationary transitions. The report's entrance-replay flag reflects deliberate
fixture activation. Scrubbed submillisecond frames are sampling evidence; the
reported 1ms duration and separate callback assertions establish reduced behavior.

This is compatibility evidence. The current file manager uses the separate
notification library; these captures do not establish actual Vue lifecycle,
mobile/keyboard workflow, text-contrast or complete panel accessibility approval.
