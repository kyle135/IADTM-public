// PCIE_TESTDlg.h : header file
//

#if !defined(AFX_PCIE_TESTDLG_H__2C77E105_9E02_475B_8E34_EA257B586DB7__INCLUDED_)
#define AFX_PCIE_TESTDLG_H__2C77E105_9E02_475B_8E34_EA257B586DB7__INCLUDED_

#if _MSC_VER > 1000
#pragma once
#endif // _MSC_VER > 1000

/////////////////////////////////////////////////////////////////////////////
// CPCIE_TESTDlg dialog

class CPCIE_TESTDlg : public CDialog
{
// Construction
public:
	CPCIE_TESTDlg(CWnd* pParent = NULL);	// standard constructor
	void OnRecieveT();
	int main_test(int pk,int pe ,int mode );
	ULONG doRead();
// Dialog Data
	//{{AFX_DATA(CPCIE_TESTDlg)
	enum { IDD = IDD_PCIE_TEST_DIALOG };
	CEdit	m_intime_speed_var;
	//}}AFX_DATA

	// ClassWizard generated virtual function overrides
	//{{AFX_VIRTUAL(CPCIE_TESTDlg)
	protected:
	virtual void DoDataExchange(CDataExchange* pDX);	// DDX/DDV support
	//}}AFX_VIRTUAL

// Implementation
protected:
	HICON m_hIcon;

	// Generated message map functions
	//{{AFX_MSG(CPCIE_TESTDlg)
	virtual BOOL OnInitDialog();
	afx_msg void OnSysCommand(UINT nID, LPARAM lParam);
	afx_msg void OnPaint();
	afx_msg HCURSOR OnQueryDragIcon();
	afx_msg void OnBtnStart();
	//}}AFX_MSG
	DECLARE_MESSAGE_MAP()
};

//{{AFX_INSERT_LOCATION}}
// Microsoft Visual C++ will insert additional declarations immediately before the previous line.

#endif // !defined(AFX_PCIE_TESTDLG_H__2C77E105_9E02_475B_8E34_EA257B586DB7__INCLUDED_)
