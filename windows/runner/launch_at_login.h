#ifndef RUNNER_LAUNCH_AT_LOGIN_H_
#define RUNNER_LAUNCH_AT_LOGIN_H_

#include <windows.h>

HRESULT GetLaunchAtLogin(bool* enabled);
HRESULT SetLaunchAtLogin(bool enabled);

#endif  // RUNNER_LAUNCH_AT_LOGIN_H_
