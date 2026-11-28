/* karabas: the USB CDC device of the Maximite (Microchip USB stack calls of Main.c) on the board: the bytes
   go to and come from the console of mm_soc (port 0 of kg_mcu2 = the USB serial of the board). Always
   "configured" (the board's MCU is the USB device). kg_mx.c. */
#pragma once
#include "kg_pic32.h"
typedef int USB_EVENT;
enum { EVENT_NONE, EVENT_CONFIGURED, EVENT_SET_DESCRIPTOR, GRG_EVENT_EP0_REQUEST, EVENT_SOF, EVENT_SUSPEND,
       EVENT_RESUME, EVENT_BUS_ERROR, EVENT_TRANSFER, EVENT_RESET, EVENT_ATTACH, EVENT_DETACH, EVENT_STALL };
enum { DETACHED_STATE, ATTACHED_STATE, POWERED_STATE, DEFAULT_STATE, ADDRESS_STATE, CONFIGURED_STATE };
extern int USBDeviceState;
extern int USBSuspendControl;
void USBDeviceInit(void);
void USBDeviceTasks(void);
int USBGetDeviceState(void);
unsigned char getsUSBUSART(char *buf, unsigned char len);  /* the bytes waiting (up to len), 0 if none */
void putUSBUSART(char *buf, unsigned char len);            /* out at once (waits a little while the port is full) */
int mUSBUSARTIsTxTrfReady(void);
void CDCTxService(void);
void CDCInitEP(void);
void USBCheckCDCRequest(void);
