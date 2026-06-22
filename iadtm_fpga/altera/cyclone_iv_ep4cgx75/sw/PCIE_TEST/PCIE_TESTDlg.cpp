// PCIE_TESTDlg.cpp : implementation file
//

#include "stdafx.h"
#include "PCIE_TEST.h"
#include "PCIE_TESTDlg.h"

#ifdef _DEBUG
#define new DEBUG_NEW
#undef THIS_FILE
static char THIS_FILE[] = __FILE__;
#endif

/////////////////////////////////////////////////////////////////////////////
// CAboutDlg dialog used for App About

class CAboutDlg : public CDialog
{
public:
	CAboutDlg();

// Dialog Data
	//{{AFX_DATA(CAboutDlg)
	enum { IDD = IDD_ABOUTBOX };
	//}}AFX_DATA

	// ClassWizard generated virtual function overrides
	//{{AFX_VIRTUAL(CAboutDlg)
	protected:
	virtual void DoDataExchange(CDataExchange* pDX);    // DDX/DDV support
	//}}AFX_VIRTUAL

// Implementation
protected:
	//{{AFX_MSG(CAboutDlg)
	//}}AFX_MSG
	DECLARE_MESSAGE_MAP()
};

CAboutDlg::CAboutDlg() : CDialog(CAboutDlg::IDD)
{
	//{{AFX_DATA_INIT(CAboutDlg)
	//}}AFX_DATA_INIT
}

void CAboutDlg::DoDataExchange(CDataExchange* pDX)
{
	CDialog::DoDataExchange(pDX);
	//{{AFX_DATA_MAP(CAboutDlg)
	//}}AFX_DATA_MAP
}

BEGIN_MESSAGE_MAP(CAboutDlg, CDialog)
	//{{AFX_MSG_MAP(CAboutDlg)
		// No message handlers
	//}}AFX_MSG_MAP
END_MESSAGE_MAP()

/////////////////////////////////////////////////////////////////////////////
// CPCIE_TESTDlg dialog

CPCIE_TESTDlg::CPCIE_TESTDlg(CWnd* pParent /*=NULL*/)
	: CDialog(CPCIE_TESTDlg::IDD, pParent)
{
	//{{AFX_DATA_INIT(CPCIE_TESTDlg)
	//}}AFX_DATA_INIT
	// Note that LoadIcon does not require a subsequent DestroyIcon in Win32
	m_hIcon = AfxGetApp()->LoadIcon(IDR_MAINFRAME);
}

void CPCIE_TESTDlg::DoDataExchange(CDataExchange* pDX)
{
	CDialog::DoDataExchange(pDX);
	//{{AFX_DATA_MAP(CPCIE_TESTDlg)
	DDX_Control(pDX, IDC_INTIME_SPEED, m_intime_speed_var);
	//}}AFX_DATA_MAP
}

BEGIN_MESSAGE_MAP(CPCIE_TESTDlg, CDialog)
	//{{AFX_MSG_MAP(CPCIE_TESTDlg)
	ON_WM_SYSCOMMAND()
	ON_WM_PAINT()
	ON_WM_QUERYDRAGICON()
	ON_BN_CLICKED(IDC_BTN_START, OnBtnStart)
	//}}AFX_MSG_MAP
END_MESSAGE_MAP()

/////////////////////////////////////////////////////////////////////////////
// CPCIE_TESTDlg message handlers
BOOL OpenPCIE();
void ClosePCIE();


BOOL CPCIE_TESTDlg::OnInitDialog()
{
	CDialog::OnInitDialog();

	// Add "About..." menu item to system menu.

	// IDM_ABOUTBOX must be in the system command range.
	ASSERT((IDM_ABOUTBOX & 0xFFF0) == IDM_ABOUTBOX);
	ASSERT(IDM_ABOUTBOX < 0xF000);

	CMenu* pSysMenu = GetSystemMenu(FALSE);
	if (pSysMenu != NULL)
	{
		CString strAboutMenu;
		strAboutMenu.LoadString(IDS_ABOUTBOX);
		if (!strAboutMenu.IsEmpty())
		{
			pSysMenu->AppendMenu(MF_SEPARATOR);
			pSysMenu->AppendMenu(MF_STRING, IDM_ABOUTBOX, strAboutMenu);
		}
	}

	// Set the icon for this dialog.  The framework does this automatically
	//  when the application's main window is not a dialog
	SetIcon(m_hIcon, TRUE);			// Set big icon
	SetIcon(m_hIcon, FALSE);		// Set small icon
	
	// TODO: Add extra initialization here
	
	if (OpenPCIE())
	{
		ClosePCIE();
		//open success
		SetDlgItemTextA(IDC_STATUS, "打开PCIE成功");

	}else
	{
        //open success
		SetDlgItemTextA(IDC_STATUS, "打开PCIE失败");
		MessageBox("请检查是否安装驱动");
	}

	return TRUE;  // return TRUE  unless you set the focus to a control
}

void CPCIE_TESTDlg::OnSysCommand(UINT nID, LPARAM lParam)
{
	if ((nID & 0xFFF0) == IDM_ABOUTBOX)
	{
		CAboutDlg dlgAbout;
		dlgAbout.DoModal();
	}
	else
	{
		CDialog::OnSysCommand(nID, lParam);
	}
}

// If you add a minimize button to your dialog, you will need the code below
//  to draw the icon.  For MFC applications using the document/view model,
//  this is automatically done for you by the framework.

void CPCIE_TESTDlg::OnPaint() 
{
	if (IsIconic())
	{
		CPaintDC dc(this); // device context for painting

		SendMessage(WM_ICONERASEBKGND, (WPARAM) dc.GetSafeHdc(), 0);

		// Center icon in client rectangle
		int cxIcon = GetSystemMetrics(SM_CXICON);
		int cyIcon = GetSystemMetrics(SM_CYICON);
		CRect rect;
		GetClientRect(&rect);
		int x = (rect.Width() - cxIcon + 1) / 2;
		int y = (rect.Height() - cyIcon + 1) / 2;

		// Draw the icon
		dc.DrawIcon(x, y, m_hIcon);
	}
	else
	{
		CDialog::OnPaint();
	}
}

// The system calls this to obtain the cursor to display while the user drags
//  the minimized window.
HCURSOR CPCIE_TESTDlg::OnQueryDragIcon()
{
	return (HCURSOR) m_hIcon;
}


extern ULONG	*buf;
extern ULONG g_dmasize;
extern ULONG g_dmadata;

extern int pk;
extern int pe;
extern int mode;

extern HANDLE IOWaiter;
extern HANDLE hFile ;
extern HANDLE	hDevice ;
extern GUID ClassGuid;
extern   HANDLE OpenByInterface(
					   GUID* pClassGuid,	// points to the GUID that identifies the interface class
					   DWORD instance,		// specifies which instance of the enumerated devices to open
					   PDWORD pError		// address of variable to receive error status
		);

extern void CloseAllHandle(int res);
extern  ULONG Test_PCITIO_IOCTL_INTCSR(ULONG sel,ULONG add,ULONG wrdata);
extern  void  doWrite();


#include <winioctl.h>
#include "..\pcitioioctl.h"
#include "..\PcitioDeviceinterface.h"	// Has class GUID definition


int g_isVerfiy=0;


ULONG CPCIE_TESTDlg::doRead()
{
	ULONG	nRead;
	int		i;
	int		j;
	int		n = g_dmasize/4;//DMA大小
	ULONG	dwBytesWritten;
    char tembuf[200]={0};
    ULONG  error_counter = 0 ;

    ULONG jjk=0;
	
	
	if (g_isVerfiy)
	{
		// Read data from driver
		ReadFile(hDevice, buf, n*4, &nRead, NULL);
		
		for (jjk=0;jjk<n;jjk++)
		{
			if (buf[jjk]!=g_dmadata) 
			{
				error_counter++;
			}
			g_dmadata++;
			jjk++;
       	}
	}
	
	return error_counter;
}


////////////////////////////////////////////////////////////////////////
// Main entry point
//
// pk 0 打印
// pe 0 存储
// mode 0 读
int CPCIE_TESTDlg::main_test(int npk,int npe ,int nmode )
{
	int		nArgIncrement = 0;
	ULONG   di;
	DWORD   dwResulta;
    ULONG   operate;
	ULONG   nBytesRead;
	DWORD	Error;
    ULONG   error_counter=0;


	 pk=npk;
	 pe=npe;
     mode=nmode;
	
	if (!OpenPCIE())
	{
		return 0;
	}
	 


	//添加中断事件消息触发
	IOWaiter = CreateEvent(NULL, FALSE, FALSE, NULL);
	if (! DeviceIoControl(
		hDevice, 
		PCITIO_IOCTL_SETEVENT,
		&IOWaiter, 
		sizeof(IOWaiter),
		NULL,
		0,
		&nBytesRead,
		NULL
		) )
	{
		CloseHandle(hDevice);
		CloseHandle(IOWaiter);
		return 0;
	}
	
    
	if (hFile==NULL)
	{
		hFile = CreateFile("DMAFILE.dat",           // open MYFILE.TXT 
			GENERIC_WRITE,              // open for reading 
			0,           // share for reading 
			NULL,                      // no security 
			CREATE_ALWAYS,             // existing file only 
			FILE_ATTRIBUTE_NORMAL,     // normal file 
			NULL);                     // no attr. template 
	}
	ULONG tt=0;
	ULONG cycle=0;
    //发送接收缓冲区定义
	buf = (ULONG *) malloc(0x400000);
	if (buf == NULL)
	{
		printf("Failed to allocate buffer for read");
		CloseAllHandle(1);
		return TRUE;
	}
	
	for (long i=0;i<0x20000;i++)
	{
		buf[i]=i;
	}
	//DMA大小定义
    g_dmasize=0x80000;
    //复位FPGA内部FIFO
    Test_PCITIO_IOCTL_INTCSR(12,0,g_dmasize);
	
	g_dmadata=0;
	//时间定义，用于测试速度
	SYSTEMTIME P;
	DWORD S,M; 
    di=0;
	
	double speed = 0;
	UINT passtime = 0;
	char buftemp[200]={0};
	ULONG  count_speed_counter=0;
#define  INTIME_CONTER 500
	
	DWORD  counter1 ,counter2 ,counter3;
	ULONG dt=g_dmasize/1024;

	ULONG nReadOrWriteCounter=0; 
	if (g_isVerfiy)
	{
		  nReadOrWriteCounter=2048;
	}else
	{
        nReadOrWriteCounter=20480;
	}

	do{
		
		if (di == 1)
		{
			GetSystemTime(  &P  );// system time);
			S=P.wSecond;
			M=P.wMinute;
			counter3=	GetTickCount();
		}
		
		if ( count_speed_counter%INTIME_CONTER== 1 )
		{
			counter1 =	GetTickCount();
		}
		
		if (mode==1)
		{
			//DMA写流程
			doWrite();
			Test_PCITIO_IOCTL_INTCSR(4,0,g_dmasize);//执行开始写数据
			dwResulta=WaitForSingleObject(IOWaiter,INFINITE);//等待中断INFINITE
			
		}else if (mode==0)
		{
			//DMA读流程
			Test_PCITIO_IOCTL_INTCSR(3,0,g_dmasize);//执行开始读数据
			dwResulta=WaitForSingleObject(IOWaiter,INFINITE);//等待中断INFINITE
			//开始读取数据
			error_counter=doRead();
			
		}
		

		    count_speed_counter++;
		   if ( count_speed_counter%(INTIME_CONTER+1) ==INTIME_CONTER )
		   {

			   counter2=GetTickCount()-counter1;
			   counter2 = counter2;
               speed = (double)(INTIME_CONTER*dt)/((double)(counter2));
			   
			   sprintf(buftemp, "DMA Speed is %fMbytes/second \r\n",speed);
			   m_intime_speed_var.SetSel(-1, -1);       //自动滚屏（其中m_Edit是EDIT筐所关联的EDIT控制对象）
			   m_intime_speed_var.ReplaceSel(buftemp);    //自动换行
			   count_speed_counter=0;
		   }

            
		    di++;
	   }
	   while (di<nReadOrWriteCounter); //循环次数
	   GetSystemTime(  &P  );// system time);
	   S=P.wSecond-S;
	   M=P.wMinute-M;
	   passtime = M*60+S;
	   //速度打印

	   speed = (double)(di*dt)/((double)(passtime*1024));
	   printf("TIME IS %d\n",M*60+S);
	   printf("DMA Speed is %fMbytes/second\n",speed);	  

	   sprintf(buftemp, "DMA Speed is %fMbytes/second\n",speed);
	   SetDlgItemText(IDC_AVERAGE_SPEED,buftemp);

	   if (g_isVerfiy)
	   {
		   char tembuf[200]={0};
		   sprintf(tembuf,"错误总数=%lx,读取总数=%d\n",error_counter , g_dmasize*nReadOrWriteCounter);
	       SetDlgItemText(IDC_VERIFY_ERROR,tembuf);
	   }



	   free(buf);

       CloseHandle(hFile);
	   CloseHandle(hDevice);
	   CloseHandle(IOWaiter);

	   return 0;
}






UINT OnRecieveMT(LPVOID pParam)
{
	CPCIE_TESTDlg* pObject = (CPCIE_TESTDlg*)pParam;
	if(pObject == NULL)
		return 1;
	pObject->OnRecieveT();
	return 0;
}


void CPCIE_TESTDlg::OnBtnStart() 
{
   
	AfxBeginThread(OnRecieveMT,this);
 
} 



void CPCIE_TESTDlg::OnRecieveT()
{
	CButton    *pButton = (CButton   *)GetDlgItem(IDC_PRINT);
    int nPrint = pButton->GetCheck();
	
	pButton = (CButton   *)GetDlgItem(IDC_STORE);
    int nStore = pButton->GetCheck();
	
	pButton = (CButton   *)GetDlgItem(IDC_WRIE);
    int mode = pButton->GetCheck();

	pButton = (CButton   *)GetDlgItem(IDC_VERIFY);
    g_isVerfiy = pButton->GetCheck();
	
	SetDlgItemText(IDC_AVERAGE_SPEED,"计算中……");
    SetDlgItemText(IDC_BTN_START,"测试ING");
	GetDlgItem(IDC_BTN_START)->EnableWindow(FALSE);
	main_test( !nPrint, !nStore , mode );
	GetDlgItem(IDC_BTN_START)->EnableWindow(TRUE);
	SetDlgItemText(IDC_BTN_START,"开始");
	
}
