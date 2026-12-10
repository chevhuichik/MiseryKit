//! focus.dll: tells a Lua script whether the game window is the foreground window.
//!
//! Lua has no way to ask Windows, and the engine exposes nothing about focus to scripts. This library is loaded with
//! `package.loadlib(path, "focus")` and called as `f(true)`. It does not link against Lua: the function only says how
//! many of its arguments to give back. Away (another program is in front, or the game is minimized) -> 1, so the call
//! returns `true`; in front -> 0, so the call returns nothing.
#![no_std]
use core::ffi::{c_int, c_void};

#[link(name = "user32")]
extern "system" {
    fn GetForegroundWindow() -> *mut c_void;
    fn GetWindowThreadProcessId(hwnd: *mut c_void, pid: *mut u32) -> u32;
}
#[link(name = "kernel32")]
extern "system" {
    fn GetCurrentProcessId() -> u32;
}

/// # Safety
/// Called by Lua as a C function with at least one argument on the stack; the state pointer is never touched.
#[no_mangle]
pub unsafe extern "C" fn focus(_lua: *mut c_void) -> c_int {
    let window = GetForegroundWindow();
    if window.is_null() {
        return 1;
    }
    let mut pid = 0u32;
    GetWindowThreadProcessId(window, &mut pid);
    (pid != GetCurrentProcessId()) as c_int
}

#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    loop {}
}
