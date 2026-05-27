
#include "WeixinStrong.h"

#include <initguid.h>
#include "guid.h"
#include "Ioctls.h"




PKEVENT  g_pEvent=NULL;




#pragma INITCODE 
 NTSTATUS DriverEntry(IN PDRIVER_OBJECT pDriverObject,
								IN PUNICODE_STRING pRegistryPath)
{
	KdPrint(("Enter DriverEntry\n"));

	pDriverObject->DriverExtension->AddDevice = HelloWDMAddDevice;
	pDriverObject->MajorFunction[IRP_MJ_PNP] = HelloWDMPnp;
	pDriverObject->MajorFunction[IRP_MJ_DEVICE_CONTROL] = DispatchControl;
	pDriverObject->MajorFunction[IRP_MJ_READ] = HelloWDMReadRoutine;
	pDriverObject->MajorFunction[IRP_MJ_CREATE] = 
	pDriverObject->MajorFunction[IRP_MJ_CLOSE] = 
	pDriverObject->MajorFunction[IRP_MJ_WRITE] = HelloWDMDispatchRoutine;
	pDriverObject->DriverUnload = HelloWDMUnload;

	KdPrint(("Leave DriverEntry\n"));
	return STATUS_SUCCESS;
}




#pragma PAGEDCODE
NTSTATUS HelloWDMAddDevice(IN PDRIVER_OBJECT DriverObject,
                           IN PDEVICE_OBJECT PhysicalDeviceObject)
{ 


	NTSTATUS status;
	PDEVICE_OBJECT fdo;
	PDEVICE_EXTENSION pdx;

		PAGED_CODE();
	KdPrint(("Enter HelloWDMAddDevice\n"));
	
	status = IoCreateDevice(
		DriverObject,
		sizeof(DEVICE_EXTENSION),
		NULL,//没有指定设备名
		FILE_DEVICE_UNKNOWN,
		0,
		TRUE,
		&fdo);
	if( !NT_SUCCESS(status))
		return status;

  fdo->Flags |=DO_DIRECT_IO/*|DO_POWER_PAGABLE*/;
	//fdo->Flags &= ~DO_DEVICE_INITIALIZING;


	
	pdx = (PDEVICE_EXTENSION)fdo->DeviceExtension;
	pdx->fdo = fdo;
	pdx->NextStackDevice = IoAttachDeviceToDeviceStack(fdo, PhysicalDeviceObject);
	pdx->pPhysicalDeviceObject=PhysicalDeviceObject;



	//创建设备接口
	status = IoRegisterDeviceInterface(PhysicalDeviceObject, &MY_WDM_DEVICE, NULL, &pdx->interfaceName);
	if( !NT_SUCCESS(status))
	{
		IoDeleteDevice(fdo);
		return status;
	}
	KdPrint(("%wZ\n",&pdx->interfaceName));
	IoSetDeviceInterfaceState(&pdx->interfaceName, TRUE);

	if( !NT_SUCCESS(status))
	{
		if( !NT_SUCCESS(status))
		{
			return status;
		}
	}




	KdPrint(("Leave HelloWDMAddDevice\n"));
	return STATUS_SUCCESS;
}




#pragma PAGEDCODE
NTSTATUS DefaultPnpHandler(PDEVICE_EXTENSION pdx, PIRP Irp)
{
	PAGED_CODE();
	KdPrint(("Enter DefaultPnpHandler\n"));
	IoSkipCurrentIrpStackLocation(Irp);
	KdPrint(("Leave DefaultPnpHandler\n"));
	return IoCallDriver(pdx->NextStackDevice, Irp);
}

#pragma LOCKEDCODE
NTSTATUS OnRequestComplete(PDEVICE_OBJECT junk, PIRP Irp, PKEVENT pev)
{							// OnRequestComplete
	//在完成例程中设置等待事件
	KeSetEvent(pev, 0, FALSE);
	//标志本IRP还需要再次被完成
	return STATUS_MORE_PROCESSING_REQUIRED;
}

///////////////////////////////////////////////////////////////////////////////

#pragma PAGEDCODE
NTSTATUS ForwardAndWait(PDEVICE_EXTENSION pdx, PIRP Irp)
{							// ForwardAndWait

	
	KEVENT event;

		PAGED_CODE();
		
	//初始化事件
	KeInitializeEvent(&event, NotificationEvent, FALSE);

	//将本层堆栈拷贝到下一层堆栈
	IoCopyCurrentIrpStackLocationToNext(Irp);
	//设置完成例程
	IoSetCompletionRoutine(Irp, (PIO_COMPLETION_ROUTINE) OnRequestComplete,
		(PVOID) &event, TRUE, TRUE, TRUE);

	//调用底层驱动，即PDO
	IoCallDriver(pdx->NextStackDevice, Irp);
	//等待PDO完成
	KeWaitForSingleObject(&event, Executive, KernelMode, FALSE, NULL);
	return Irp->IoStatus.Status;
}							// ForwardAndWait






#pragma PAGEDCODE
NTSTATUS HandleRemoveDevice(PDEVICE_EXTENSION pdx, PIRP Irp)
{
	NTSTATUS status ={0};
	PHYSICAL_ADDRESS		phyAddr;
	ULONG  BufferLogicalAddress;
		
	status=DefaultPnpHandler(pdx, Irp);
	KdPrint(("Enter HandleRemoveDevice\n"));

	Irp->IoStatus.Status = STATUS_SUCCESS;


	IoSetDeviceInterfaceState(&pdx->interfaceName, FALSE);
	RtlFreeUnicodeString(&pdx->interfaceName);

    //调用IoDetachDevice()把fdo从设备栈中脱开：
    if (pdx->NextStackDevice)
        IoDetachDevice(pdx->NextStackDevice);
	
    //删除fdo：
    IoDeleteDevice(pdx->fdo);

     //删除中断
     if(pdx->InterruptObject)
     {
        IoDisconnectInterrupt(pdx->InterruptObject);
     }


    // Release the buffer
 if(pdx->pVirtualAddr)
{
    pdx->pDmaAdapter->DmaOperations->FreeCommonBuffer(
    pdx->pDmaAdapter,
    0x400000,
    pdx->phyAddr,    // Set logical address
    pdx->pVirtualAddr,
    TRUE               // Enable Caching for buffer?
    );
}


    // Verify DMA Adapter was created
    if (pdx->pDmaAdapter )
    {
    // Delete the DMA Adapter
       pdx->pDmaAdapter->DmaOperations->PutDmaAdapter(
        pdx->pDmaAdapter
        );
    }


  


	
	KdPrint(("Leave HandleRemoveDevice\n"));
	return status;
}

BOOLEAN OnInterrupt(PKINTERRUPT InterruptObject, PDEVICE_EXTENSION pdx)
{							// OnInterrupt

    U32               InterruptSource;

	

    //中断服务
	unsigned int state;


 //读中断寄存器
	state=PLX_REG_READ(pdx, 0x4);
	//判断是否是pci开发板的中断
	if ((state&0x3)!=0x3) return FALSE;



	if ((state&0x3)==0x3) 
	{
		//清中断
        PLX_REG_WRITE(pdx,0x4,0x0);//写中断寄存器
		
          InterruptSource=0;
            KeInsertQueueDpc(
                &(pdx->DpcForIsr),
                (VOID *)InterruptSource,
                (VOID *)NULL
                );
	}



	return TRUE;
}		



VOID
DpcForIsr(
    PKDPC pDpc,
    PVOID pContext,
    PVOID pArg1,
    PVOID pArg2
    )
{
    U32               RegValue;
    PIRP              pIrp;
    LIST_ENTRY        IrpsToCompleteList;
    PLIST_ENTRY       pNextEntry;
    PLIST_ENTRY       pCurrentEntry;
//    PLX_REG_DATA      RegData;
 //   INTR_WAIT_OBJECT *pEvent;
    DEVICE_EXTENSION *pdx;


    pdx = (DEVICE_EXTENSION *)pContext;

    if(g_pEvent)
    	{
	   KeSetEvent((PRKEVENT)g_pEvent, IO_DISK_INCREMENT, 0);
    	}

}




#pragma PAGEDCODE
NTSTATUS InitMyPCI(IN PDEVICE_EXTENSION pdx,IN PCM_PARTIAL_RESOURCE_LIST list)
{
	PDEVICE_OBJECT fdo = pdx->fdo;
    ULONG i;
	ULONG vector;
	KIRQL irql;
	KINTERRUPT_MODE mode;
	KAFFINITY affinity;
	BOOLEAN irqshare;
	BOOLEAN gotinterrupt = FALSE;
NTSTATUS status ;
	PHYSICAL_ADDRESS portbase;
	BOOLEAN gotport = FALSE;

		
	PCM_PARTIAL_RESOURCE_DESCRIPTOR resource = &list->PartialDescriptors[0];
	ULONG nres = list->Count;
	BOOLEAN IsMem0 = TRUE;
	for ( i = 0; i < nres; ++i, ++resource)
		{						// for each resource
		switch (resource->Type)
			{					// switch on resource type
		case CmResourceTypePort:
			portbase = resource->u.Port.Start;
			pdx->nports = resource->u.Port.Length;
			pdx->mappedport = (resource->Flags & CM_RESOURCE_PORT_IO) == 0;
			gotport = TRUE;

				
			break;

		case CmResourceTypeMemory:
			if (IsMem0) 
			{
				pdx->MemBar0 = (PUCHAR)MmMapIoSpace(resource->u.Memory.Start,
					resource->u.Memory.Length,
					MmNonCached);
				pdx->nMem0 = resource->u.Memory.Length;
				IsMem0 = FALSE;
			}else  if(0)
			{
				pdx->MemBar1 = (PUCHAR)MmMapIoSpace(resource->u.Memory.Start,
					resource->u.Memory.Length,
					MmNonCached);
				pdx->nMem1 = resource->u.Memory.Length;
			}

			break;

		case CmResourceTypeInterrupt:
			irql = (KIRQL) resource->u.Interrupt.Level;
			vector = resource->u.Interrupt.Vector;
			affinity = resource->u.Interrupt.Affinity;
			mode = (resource->Flags == CM_RESOURCE_INTERRUPT_LATCHED)
				? Latched : LevelSensitive;
			irqshare = resource->ShareDisposition == CmResourceShareShared;
			gotinterrupt = TRUE;
			
			break;

		default:
			KdPrint(("Unexpected I/O resource type %d\n", resource->Type));
			break;
			}					// switch on resource type
		}						// for each resource

	if (!(TRUE&& gotport&& gotinterrupt	))
		{
		KdPrint((" Didn't get expected I/O resources\n"));
		return STATUS_DEVICE_CONFIGURATION_ERROR;
		}

	if (pdx->mappedport)
		{						// map port address for RISC platform
		pdx->portbase = (PUCHAR) MmMapIoSpace(portbase, pdx->nports, MmNonCached);
		if (!pdx->mappedport)
			{
			KdPrint(("Unable to map port range %I64X, length %X\n", portbase, pdx->nports));
			return STATUS_INSUFFICIENT_RESOURCES;
			}
		}						// map port address for RISC platform
	else
		pdx->portbase = (PUCHAR) portbase.QuadPart;





{
#define MAX_DMA_LENGTH	0x200000	// 0x100000 is 1 MB
  ULONG               NumMapRegisters;


	// Initialize the device descriptor for the DMA object using the assigned resource
	DEVICE_DESCRIPTION dd;
	RtlZeroMemory(&dd, sizeof(dd));
	dd.Version = DEVICE_DESCRIPTION_VERSION;
	dd.Master = TRUE;
	dd.ScatterGather = FALSE;
	dd.DemandMode = TRUE;
	dd.AutoInitialize = FALSE;
	dd.Dma32BitAddresses = TRUE;
	dd.IgnoreCount = FALSE;
	dd.DmaChannel = 0;
	dd.InterfaceType = PCIBus;
	dd.DmaWidth = Width32Bits;	// PCI default width
	dd.DmaSpeed = Compatible;
	dd.MaximumLength = MAX_DMA_LENGTH;//Specifies the maximum number of bytes the device can handle in each DMA operation. 



    // OS will assign map register count
    NumMapRegisters = 0;

    // Allocate a DMA adapter object
    pdx->pDmaAdapter =
        IoGetDmaAdapter(
            pdx->pPhysicalDeviceObject,
            &dd,
            &NumMapRegisters
            );


      if (pdx->pDmaAdapter == NULL)
    {
        KdPrint(("ERROR - DMA Adapter allocation failed\n"));
        return STATUS_INSUFFICIENT_RESOURCES;
    }

         pdx->pVirtualAddr =
            pdx->pDmaAdapter->DmaOperations->AllocateCommonBuffer(  //PASSIVE
                pdx->pDmaAdapter,
                0x400000,
                &(pdx->phyAddr),
                TRUE               // Enable Caching for buffer?
                );


  if(  pdx->pVirtualAddr == NULL)
  	{
                KdPrint(("ERROR - DMA Adapter allocation failed\n"));
        return STATUS_INSUFFICIENT_RESOURCES;

  	}

	KdPrint((" pdx->pDmaAdapter = 0x%08x \n" ,   pdx->pDmaAdapter ));

}


              // Initialize the interrupt DPC
              KeInitializeDpc(
                  &(pdx->DpcForIsr),
                  DpcForIsr,
                  pdx
                  );
			  



	 status = IoConnectInterrupt(
	 	&pdx->InterruptObject,
	 	(PKSERVICE_ROUTINE) OnInterrupt,
		(PVOID) pdx,
		NULL, 
		vector, 
		irql, 
		irql,
		mode,
		TRUE, 
		affinity,
		FALSE)
		;
	if (!NT_SUCCESS(status))
		{
		KdPrint(("IoConnectInterrupt failed - %X\n", status));
		if (pdx->portbase && pdx->mappedport)
			MmUnmapIoSpace(pdx->portbase, pdx->nports);
		pdx->portbase = NULL;
		return status;
		}




/*
#define IMAGE_LENGTH (640*480)
	//申请一段连续物理地址来读取图像
{

#include <Ntddk.h>
	PHYSICAL_ADDRESS maxAddress;

	PHYSICAL_ADDRESS pycialAddressForImage;
	maxAddress.u.LowPart = 0xFFFFFFFF;
	maxAddress.u.HighPart = 0;

	pdx->MemForImage = MmAllocateContiguousMemory(IMAGE_LENGTH,maxAddress);

	 pycialAddressForImage = MmGetPhysicalAddress(pdx->MemForImage);

	WRITE_REGISTER_BUFFER_UCHAR((PUCHAR)pdx->MemBar0+0x10000,
		(PUCHAR)&pycialAddressForImage.u.LowPart,4);
	
}

*/

	return STATUS_SUCCESS;	

	
}




#pragma PAGEDCODE
NTSTATUS HandleStartDevice(PDEVICE_EXTENSION pdx, PIRP Irp)
{

PIO_STACK_LOCATION stack;

	PCM_PARTIAL_RESOURCE_LIST translated;
NTSTATUS status =STATUS_SUCCESS;


	
	PAGED_CODE();
	KdPrint(("Enter HandleStartDevice\n"));

	//转发IRP并等待返回
	 status = ForwardAndWait(pdx,Irp);
	if (!NT_SUCCESS(status))
	{
		Irp->IoStatus.Status = status;
		IoCompleteRequest(Irp, IO_NO_INCREMENT);
		return status;
	}

	//得到当前堆栈
	 stack = IoGetCurrentIrpStackLocation(Irp);

	//从当前堆栈得到翻译信息

	if (stack->Parameters.StartDevice.AllocatedResourcesTranslated)
		translated = &stack->Parameters.StartDevice.AllocatedResourcesTranslated->List[0].PartialResourceList;
	else
		translated = NULL;

	KdPrint(("Init the PCI card!\n"));

	if(translated)
      {

	 //  PCM_PARTIAL_RESOURCE_LIST ResourceListRaw=  &stack->Parameters.StartDevice.AllocatedResources->List[0].PartialResourceList;
       status=  InitMyPCI(pdx,translated );
      }

	//完成IRP
	Irp->IoStatus.Status = status;
	IoCompleteRequest(Irp, IO_NO_INCREMENT);

	KdPrint(("Leave HandleStartDevice\n"));
	return status;
}

/************************************************************************
* 函数名称:HelloWDMPnp
* 功能描述:对即插即用IRP进行处理
* 参数列表:
      fdo:功能设备对象
      Irp:从IO请求包
* 返回 值:返回状态
*************************************************************************/
#pragma PAGEDCODE
NTSTATUS HelloWDMPnp(IN PDEVICE_OBJECT fdo,
                        IN PIRP Irp)
{

ULONG fcn ;
NTSTATUS status ;
	PIO_STACK_LOCATION stack ;
	PDEVICE_EXTENSION pdx;
	
	PAGED_CODE();

	KdPrint(("Enter HelloWDMPnp\n"));
	  status = STATUS_SUCCESS;
	  pdx = (PDEVICE_EXTENSION) fdo->DeviceExtension;
	  stack = IoGetCurrentIrpStackLocation(Irp);

	  	{
	static NTSTATUS (*fcntab[])(PDEVICE_EXTENSION pdx, PIRP Irp) = 
	{
		HandleStartDevice,		// IRP_MN_START_DEVICE
		DefaultPnpHandler,		// IRP_MN_QUERY_REMOVE_DEVICE
		HandleRemoveDevice,		// IRP_MN_REMOVE_DEVICE
		DefaultPnpHandler,		// IRP_MN_CANCEL_REMOVE_DEVICE
		DefaultPnpHandler,		// IRP_MN_STOP_DEVICE
		DefaultPnpHandler,		// IRP_MN_QUERY_STOP_DEVICE
		DefaultPnpHandler,		// IRP_MN_CANCEL_STOP_DEVICE
		DefaultPnpHandler,		// IRP_MN_QUERY_DEVICE_RELATIONS
		DefaultPnpHandler,		// IRP_MN_QUERY_INTERFACE
		DefaultPnpHandler,		// IRP_MN_QUERY_CAPABILITIES
		DefaultPnpHandler,		// IRP_MN_QUERY_RESOURCES
		DefaultPnpHandler,		// IRP_MN_QUERY_RESOURCE_REQUIREMENTS
		DefaultPnpHandler,		// IRP_MN_QUERY_DEVICE_TEXT
		DefaultPnpHandler,		// IRP_MN_FILTER_RESOURCE_REQUIREMENTS
		DefaultPnpHandler,		// 
		DefaultPnpHandler,		// IRP_MN_READ_CONFIG
		DefaultPnpHandler,		// IRP_MN_WRITE_CONFIG
		DefaultPnpHandler,		// IRP_MN_EJECT
		DefaultPnpHandler,		// IRP_MN_SET_LOCK
		DefaultPnpHandler,		// IRP_MN_QUERY_ID
		DefaultPnpHandler,		// IRP_MN_QUERY_PNP_DEVICE_STATE
		DefaultPnpHandler,		// IRP_MN_QUERY_BUS_INFORMATION
		DefaultPnpHandler,		// IRP_MN_DEVICE_USAGE_NOTIFICATION
		DefaultPnpHandler,		// IRP_MN_SURPRISE_REMOVAL
	};
	  		
	  fcn = stack->MinorFunction;
	if (fcn >= arraysize(fcntab))
	{						// 未知的子功能代码
		status = DefaultPnpHandler(pdx, Irp); // some function we don't know about
		return status;
	}	



	status = (*fcntab[fcn])(pdx, Irp);



	}
	KdPrint(("Leave HelloWDMPnp\n"));
	return status;
}






#pragma PAGEDCODE
NTSTATUS HelloWDMReadRoutine1(IN PDEVICE_OBJECT fdo,
								 IN PIRP Irp)
{


	
           NTSTATUS status={0};
           PIO_STACK_LOCATION stack=NULL;
           ULONG ulReadLength =0;
           ULONG mdl_length =0;
           PVOID mdl_address =0;
           ULONG mdl_offset =0;
   
PDEVICE_EXTENSION  pdx;
//	PAGED_CODE();
  pdx = (PDEVICE_EXTENSION) fdo->DeviceExtension;
	 status = STATUS_SUCCESS;


 	 stack = IoGetCurrentIrpStackLocation(Irp);

 	 ulReadLength = stack->Parameters.Read.Length;
	 mdl_length = MmGetMdlByteCount(Irp->MdlAddress);
	 mdl_address = MmGetMdlVirtualAddress(Irp->MdlAddress);
	 mdl_offset = MmGetMdlByteOffset(Irp->MdlAddress);
	

	 

	
	Irp->IoStatus.Status = STATUS_SUCCESS;
	Irp->IoStatus.Information = 4;	// no bytes xfered
	IoCompleteRequest( Irp, IO_NO_INCREMENT );
	KdPrint(("Leave HelloWDMDispatchRoutine\n"));
	return STATUS_SUCCESS;
}




#define MAX_TRANSFER	0x200000
#pragma PAGEDCODE
NTSTATUS HelloWDMReadRoutine(IN PDEVICE_OBJECT pDevObj,
								 IN PIRP pIrp)
{


           NTSTATUS status={0};
           PIO_STACK_LOCATION stack=NULL;
           ULONG ulReadLength =0;
           ULONG mdl_length =0;
           PVOID mdl_address =0;
           ULONG mdl_offset =0;

   
PDEVICE_EXTENSION  pdx;
//	PAGED_CODE();
  pdx = (PDEVICE_EXTENSION) pDevObj->DeviceExtension;
	 status = STATUS_SUCCESS;






	
 	 stack = IoGetCurrentIrpStackLocation(pIrp);

 	 ulReadLength = stack->Parameters.Read.Length;


	 mdl_length = MmGetMdlByteCount(pIrp->MdlAddress);
	 mdl_address = MmGetMdlVirtualAddress(pIrp->MdlAddress);
	 mdl_offset = MmGetMdlByteOffset(pIrp->MdlAddress);
	


	if  ( (mdl_length!=ulReadLength) || (pdx->pVirtualAddr ==NULL))
	{
		//MDL的长度应该和读长度相等，否则该操作应该设为不成功
		pIrp->IoStatus.Information = 0;
		status = STATUS_UNSUCCESSFUL;
		KdPrint(("restart pc \n"));
		
	}else
	{


          			//用MmGetSystemAddressForMdlSafe得到MDL在内核模式下的映射
          		PVOID kernel_address = MmGetSystemAddressForMdlSafe(pIrp->MdlAddress,NormalPagePriority);
          
           if(mdl_length < MAX_TRANSFER)
          	{
          	       RtlCopyMemory(kernel_address, pdx->pVirtualAddr ,mdl_length);
          		ulReadLength = mdl_length;
				
           	}
          	else
          	{
          
                 	RtlCopyMemory(kernel_address,pdx->pVirtualAddr,MAX_TRANSFER);
          		ulReadLength= MAX_TRANSFER;
					
          	}
       pIrp->IoStatus.Information = ulReadLength;
	
       }
	


	pIrp->IoStatus.Status = status;
	
	IoCompleteRequest( pIrp, IO_NO_INCREMENT );


	return status;
}


#pragma PAGEDCODE
NTSTATUS HelloWDMCloseRoutine(IN PDEVICE_OBJECT fdo,
								 IN PIRP Irp)
{
	PAGED_CODE();
	KdPrint(("Enter HelloWDMDispatchRoutine\n"));
	g_pEvent=NULL;
	Irp->IoStatus.Status = STATUS_SUCCESS;
	Irp->IoStatus.Information = 0;	// no bytes xfered
	IoCompleteRequest( Irp, IO_NO_INCREMENT );
	KdPrint(("Leave HelloWDMDispatchRoutine\n"));
	return STATUS_SUCCESS;
}


#pragma PAGEDCODE
NTSTATUS HelloWDMDispatchRoutine(IN PDEVICE_OBJECT fdo,
								 IN PIRP Irp)
{
	PAGED_CODE();
	KdPrint(("Enter HelloWDMDispatchRoutine\n"));
	Irp->IoStatus.Status = STATUS_SUCCESS;
	Irp->IoStatus.Information = 0;	// no bytes xfered
	IoCompleteRequest( Irp, IO_NO_INCREMENT );
	KdPrint(("Leave HelloWDMDispatchRoutine\n"));
	return STATUS_SUCCESS;
}




#pragma PAGEDCODE
void HelloWDMUnload(IN PDRIVER_OBJECT DriverObject)
{
	PAGED_CODE();
	KdPrint(("Enter HelloWDMUnload\n"));
	KdPrint(("Leave HelloWDMUnload\n"));
}

NTSTATUS CompleteRequest(IN PIRP Irp, IN NTSTATUS status, IN ULONG_PTR info)
{							// CompleteRequest
	Irp->IoStatus.Status = status;
	Irp->IoStatus.Information = info;
	IoCompleteRequest(Irp, IO_NO_INCREMENT);
	return status;
}




NTSTATUS  PCITIO_IOCTL_INTCSR_Handler (  IN  PDEVICE_OBJECT   fdo   ,  IN PIRP pIrp)
{
PDEVICE_EXTENSION   pdx;
 MESSAGE  msg ;


 
  pdx = (PDEVICE_EXTENSION) fdo->DeviceExtension;

    msg = *(MESSAGE *)(pIrp->AssociatedIrp.SystemBuffer);
 

    if ( msg.MessageMailBox==3) 
	{
	//写dma传送首地址
   	  PLX_REG_WRITE(pdx,0x8,pdx->phyAddr.LowPart );
	//写dma传送字节数
	  PLX_REG_WRITE(pdx, 0xc,msg.Messagewrdata);
	//开中断
	PLX_REG_WRITE(pdx,0x4,0x2);
	
	PLX_REG_WRITE(pdx,0x10,0x100);

	}


	
    if (msg.MessageMailBox==4) 
	{
	//写dma传送首地址
	PLX_REG_WRITE(pdx,0x8,pdx->phyAddr.LowPart );
	//写dma传送字节数
	PLX_REG_WRITE(pdx,0xc,msg.Messagewrdata);
	//开中断
	PLX_REG_WRITE(pdx,0x4,0x2);

	PLX_REG_WRITE(pdx, 0x10,0x1);

	}

    if (msg.MessageMailBox==12) 
	{

	PLX_REG_WRITE(pdx , 0x10,0x80000000);
	PLX_REG_WRITE(pdx , 0x10,0x0);
    }




}




	
NTSTATUS DispatchControl(PDEVICE_OBJECT fdo, PIRP Irp)
{							// DispatchControl
	


	NTSTATUS status;

	ULONG info = 0;

	
	PDEVICE_EXTENSION pdx = (PDEVICE_EXTENSION) fdo->DeviceExtension;
	PIO_STACK_LOCATION stack = IoGetCurrentIrpStackLocation(Irp);
	ULONG cbin = stack->Parameters.DeviceIoControl.InputBufferLength;
	ULONG cbout = stack->Parameters.DeviceIoControl.OutputBufferLength;
	ULONG code = stack->Parameters.DeviceIoControl.IoControlCode;

	switch (code)
	{						// process request




	/*
	case IOCTL_READ_BASE_BAR0:
		{
			ULONG offset = *(ULONG*)(Irp->AssociatedIrp.SystemBuffer);
			PUCHAR buff = (PUCHAR)ExAllocatePool(NonPagedPool,cbout);
			READ_REGISTER_BUFFER_UCHAR((PUCHAR)pdx->MemBar0+offset,buff,cbout);
			RtlCopyMemory(Irp->AssociatedIrp.SystemBuffer, buff, cbout);
			ExFreePool(buff);
			info = cbout;
			break;
		}
	case IOCTL_WRITE_BASE_BAR0:
		{

			PUCHAR buff ;
			ULONG nInputNumber;
                    ULONG offset;
			
			int* tempPointer = (int*)Irp->AssociatedIrp.SystemBuffer;
			 offset = *(ULONG*)(tempPointer);
			tempPointer++;
			 buff = *(PUCHAR*)(tempPointer);
			tempPointer++;
			 nInputNumber = *(ULONG*)(tempPointer);
			WRITE_REGISTER_BUFFER_UCHAR((PUCHAR)pdx->MemBar0+offset,buff,nInputNumber);
			break;
		}
	case IOCTL_READ_BASE_BAR2:
		{
			ULONG offset = *(ULONG*)(Irp->AssociatedIrp.SystemBuffer);
			PUCHAR buff = (PUCHAR)ExAllocatePool(NonPagedPool,cbout);
			READ_PORT_BUFFER_UCHAR(pdx->portbase+offset,buff,cbout);
			RtlCopyMemory(Irp->AssociatedIrp.SystemBuffer, buff, cbout);
			ExFreePool(buff);
			info = cbout;
			break;
		}
	case IOCTL_WRITE_BASE_BAR2:
		{
			PUCHAR buff ;
			ULONG nInputNumber;
			int* tempPointer = (int*)Irp->AssociatedIrp.SystemBuffer;
			ULONG offset = *(ULONG*)(tempPointer);
			tempPointer++;
			 buff = *(PUCHAR*)(tempPointer);
			tempPointer++;
			 nInputNumber = *(ULONG*)(tempPointer);
			WRITE_PORT_BUFFER_UCHAR(pdx->portbase+offset,buff,nInputNumber);
			break;
		}
	case IOCTL_READ_IMAGE:
		{
			
			PUCHAR buff = (PUCHAR)ExAllocatePool(NonPagedPool,cbout);
			READ_REGISTER_BUFFER_UCHAR((PUCHAR)pdx->MemForImage,buff,cbout);
			RtlCopyMemory(Irp->AssociatedIrp.SystemBuffer, buff, cbout);
			ExFreePool(buff);
			info = cbout;
			break; 
		}
	case IOCTL_WRITE_IMAGE:
		{
			PUCHAR buff = (PUCHAR)ExAllocatePool(NonPagedPool,cbin);
			RtlCopyMemory(buff,Irp->AssociatedIrp.SystemBuffer,cbin);
			WRITE_REGISTER_BUFFER_UCHAR((PUCHAR)pdx->MemForImage,buff,cbin);
			ExFreePool(buff);
			info = cbin;
			break; 
		}
	case IOCTL_ENABLE_INT:
		{
			//允许中断
			UCHAR HSR = READ_PORT_UCHAR(pdx->portbase);
			HSR = HSR & 0xFB;
			WRITE_PORT_UCHAR(pdx->portbase,HSR);
			break;
		}

	case IOCTL_DISABLE_INT:
		{
			//关中断
			UCHAR HSR  = READ_PORT_UCHAR(pdx->portbase);
			HSR = HSR | 0x4;
			WRITE_PORT_UCHAR(pdx->portbase,HSR);
			break;
		}
*/

	

      //传递EVENT
      case    IOCTL_SETEVENT:
      		{

           HANDLE  hEvent;


          hEvent=*(ULONG*)(Irp->AssociatedIrp.SystemBuffer);
            status = ObReferenceObjectByHandle(hEvent,
				   EVENT_MODIFY_STATE,
				   *ExEventObjectType,
				   KernelMode,
				   (PVOID*) &g_pEvent,
				   NULL);

			
	  
      			break;
      			
      		}


	  
	  
      
      //命令
      case   IOCTL_INTCSR :
      		{
      
                 status = PCITIO_IOCTL_INTCSR_Handler(fdo , Irp);
      
      			break;
      		}

	default:
		status = STATUS_INVALID_DEVICE_REQUEST;
		break;

	}						// process request

	return CompleteRequest(Irp, status, info);
}
