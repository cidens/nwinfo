// http://www.dinop.com/vc/service_ctrl.html (ja)

#pragma once

#include <winsvc.h>

// Only query the running state. Never start or reconfigure the service.
inline bool IsWmiRunning()
{
	SC_HANDLE manager = OpenSCManagerW(NULL, NULL, SC_MANAGER_CONNECT);
	if (!manager)
		return false;
	SC_HANDLE service = OpenServiceW(manager, L"Winmgmt", SERVICE_QUERY_STATUS);
	CloseServiceHandle(manager);
	if (!service)
		return false;
	SERVICE_STATUS status = {};
	bool running = QueryServiceStatus(service, &status) && status.dwCurrentState == SERVICE_RUNNING;
	CloseServiceHandle(service);
	return running;
}
