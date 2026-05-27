#include <NTDDk.h>


typedef struct _DEVICE_EXTENSION
{
	PDEVICE_OBJECT fdo;
	PDEVICE_OBJECT NextStackDevice;
	UNICODE_STRING interfaceName;   //设备接口

	PKINTERRUPT InterruptObject;			// address of interrupt object
	PUCHAR portbase;						// IO端口地址
	ULONG nports;							//IO端口地址的数量
	PUCHAR MemBar0;							//内存基地址0
	ULONG nMem0;							//基地址BAR0占用字节数
	PUCHAR MemBar1;							//内存基地址1
	ULONG nMem1;							//基地址BAR1占用字节数
	PVOID MemForImage;						//连续物理地址用来dma读取图像
	BOOLEAN mappedport;						//如果为真需要做IO端口映射




    PDMA_ADAPTER        pDmaAdapter;                // DMA Adapter object for allocating physical memory
  DEVICE_OBJECT      *pPhysicalDeviceObject;
	PHYSICAL_ADDRESS		phyAddr;	// physical address to send to DMA controller
	PVOID				pVirtualAddr;	// linear address of the DMA buffer



    KDPC                DpcForIsr;
  
	
} DEVICE_EXTENSION, *PDEVICE_EXTENSION;





#define     U8  UCHAR
#define     U32  ULONG
#define U16   USHORT


#define PLX_REG_READ(pdx, offset)                         \
    READ_REGISTER_ULONG(                                  \
        (U32*)((((pdx)->MemBar0)) + (offset))  \
        )

#define PLX_REG_WRITE(pdx, offset, value)                 \
    WRITE_REGISTER_ULONG(                                 \
        (U32*)((((pdx)->MemBar0)) + (offset)), \
        value                                             \
        )


/*
#define PLX_REG_READ(pdx, offset)                         \
    READ_REGISTER_ULONG64(                                  \
        (U32*)(((U32)((pdx)->MemBar0)) + (offset))  \
        )

#define PLX_REG_WRITE(pdx, offset, value)                 \
    WRITE_REGISTER_ULONG64(                                 \
        (U32*)(((U32)((pdx)->MemBar0)) + (offset)), \
        value                                             \
        )
*/






#define PAGEDCODE code_seg("PAGE")
#define LOCKEDCODE code_seg()
#define INITCODE code_seg("INIT")

#define PAGEDDATA data_seg("PAGE")
#define LOCKEDDATA data_seg()
#define INITDATA data_seg("INIT")

#define arraysize(p) (sizeof(p)/sizeof((p)[0]))

NTSTATUS HelloWDMAddDevice(IN PDRIVER_OBJECT DriverObject,
                           IN PDEVICE_OBJECT PhysicalDeviceObject);
NTSTATUS HelloWDMPnp(IN PDEVICE_OBJECT fdo,
                        IN PIRP Irp);
NTSTATUS HelloWDMDispatchRoutine(IN PDEVICE_OBJECT fdo,
								 IN PIRP Irp);
void HelloWDMUnload(IN PDRIVER_OBJECT DriverObject);


NTSTATUS DriverEntry(IN PDRIVER_OBJECT DriverObject,
                     IN PUNICODE_STRING RegistryPath);


NTSTATUS DispatchControl(PDEVICE_OBJECT fdo, PIRP Irp);

NTSTATUS HelloWDMReadRoutine(IN PDEVICE_OBJECT pDevObj,
								 IN PIRP pIrp);

