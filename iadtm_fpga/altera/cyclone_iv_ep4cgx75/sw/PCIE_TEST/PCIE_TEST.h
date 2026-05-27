// PCIE_TEST.h : main header file for the PCIE_TEST application
//

#if !defined(AFX_PCIE_TEST_H__8B00FFB5_6CCF_49E2_AE69_563ED1B0774E__INCLUDED_)
#define AFX_PCIE_TEST_H__8B00FFB5_6CCF_49E2_AE69_563ED1B0774E__INCLUDED_

#if _MSC_VER > 1000
#pragma once
#endif // _MSC_VER > 1000

#ifndef __AFXWIN_H__
	#error include 'stdafx.h' before including this file for PCH
#endif

#include "resource.h"		// main symbols

/////////////////////////////////////////////////////////////////////////////
// CPCIE_TESTApp:
// See PCIE_TEST.cpp for the implementation of this class
//

class CPCIE_TESTApp : public CWinApp
{
public:
	CPCIE_TESTApp();

// Overrides
	// ClassWizard generated virtual function overrides
	//{{AFX_VIRTUAL(CPCIE_TESTApp)
	public:
	virtual BOOL InitInstance();
	//}}AFX_VIRTUAL

// Implementation

	//{{AFX_MSG(CPCIE_TESTApp)
		// NOTE - the ClassWizard will add and remove member functions here.
		//    DO NOT EDIT what you see in these blocks of generated code !
	//}}AFX_MSG
	DECLARE_MESSAGE_MAP()
};


/////////////////////////////////////////////////////////////////////////////

//{{AFX_INSERT_LOCATION}}
// Microsoft Visual C++ will insert additional declarations immediately before the previous line.

#endif // !defined(AFX_PCIE_TEST_H__8B00FFB5_6CCF_49E2_AE69_563ED1B0774E__INCLUDED_)
