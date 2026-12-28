#include-once
; ---------------------------------------------------------------------------
; Configuration (gdownloader.ini) load and save
;
; Only download-related settings are kept: the fixed download folder, the
; download tuning (retries, segments), the download network proxy and the
; accelerator options. There is no repository configuration.
; ---------------------------------------------------------------------------
Func LoadSettings()
	; The download URL is deliberately not persisted: the window always opens
	; with an empty URL field.
	$g_downloadPath = StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadPath', $g_downloadPath), 3)
	$g_userAgent = StringStripWS(IniRead($g_iniFile, 'Internet', 'UserAgent', $g_userAgent), 3)
	$g_downloadRetries = Int(IniRead($g_iniFile, 'Internet', 'DownloadRetries', $g_downloadRetries))
	If $g_downloadRetries < 0 Then $g_downloadRetries = 0
	$g_downloadSegments = Int(IniRead($g_iniFile, 'Internet', 'DownloadSegments', $g_downloadSegments))
	If $g_downloadSegments < 1 Then $g_downloadSegments = 1
	$g_segmentThreshold = Int(IniRead($g_iniFile, 'Internet', 'SegmentThreshold', $g_segmentThreshold))
	If $g_segmentThreshold < 0 Then $g_segmentThreshold = 0

	; Download network proxy (download window).
	$g_dlProxyEnabled = StringLower(StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadProxyEnabled', $g_dlProxyEnabled), 3))
	If $g_dlProxyEnabled <> 'yes' And $g_dlProxyEnabled <> 'no' Then $g_dlProxyEnabled = 'no'
	$g_dlProxyServer = StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadProxyServer', $g_dlProxyServer), 3)
	; Proxy account (optional). The password is stored in plain text on
	; purpose (local ini file); it is not stripped so passwords with leading
	; or trailing spaces survive the round trip.
	$g_dlProxyUser = StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadProxyUser', $g_dlProxyUser), 3)
	$g_dlProxyPassword = IniRead($g_iniFile, 'Internet', 'DownloadProxyPassword', $g_dlProxyPassword)

	; Accelerated download links (GitHub download accelerators).
	$g_dlAccelEnabled = StringLower(StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadAccelEnabled', $g_dlAccelEnabled), 3))
	If $g_dlAccelEnabled <> 'yes' And $g_dlAccelEnabled <> 'no' Then $g_dlAccelEnabled = 'no'
	; The accelerator list (pipe-separated, edited in the window's edit
	; dialog). An empty value means an empty list (no acceleration); the
	; initial four addresses are restored by deleting this file.
	Local $sAccelList = StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadAccelList', ''), 3)
	Local $aAccelList = 0
	If $sAccelList <> '' Then $aAccelList = StringSplit($sAccelList, '|')
	Local $nAccel = 0
	If IsArray($aAccelList) Then
		For $i = 1 To $aAccelList[0]
			Local $addr = _AccelNormalize($aAccelList[$i])
			If $addr = '' Then ContinueLoop
			ReDim $g_accelList[$nAccel + 1]
			$g_accelList[$nAccel] = $addr
			$nAccel += 1
		Next
	EndIf
	$g_dlAccelSelected = StringStripWS(IniRead($g_iniFile, 'Internet', 'DownloadAccelSelected', $g_dlAccelSelected), 3)
	If $nAccel > 0 And Not _AccelIsKnown($g_dlAccelSelected) Then $g_dlAccelSelected = $g_accelList[0]

	If $g_userAgent = '' Then $g_userAgent = 'GDownloader/1.0'
	LogW('Settings loaded from: ' & $g_iniFile)
EndFunc

Func SaveSettings()
	; The download URL is not saved (see LoadSettings).
	IniWrite($g_iniFile, 'Internet', 'DownloadPath', $g_downloadPath)
	IniWrite($g_iniFile, 'Internet', 'UserAgent', $g_userAgent)
	IniWrite($g_iniFile, 'Internet', 'DownloadRetries', $g_downloadRetries)
	IniWrite($g_iniFile, 'Internet', 'DownloadSegments', $g_downloadSegments)
	IniWrite($g_iniFile, 'Internet', 'SegmentThreshold', $g_segmentThreshold)
	IniWrite($g_iniFile, 'Internet', 'DownloadProxyEnabled', $g_dlProxyEnabled)
	IniWrite($g_iniFile, 'Internet', 'DownloadProxyServer', $g_dlProxyServer)
	IniWrite($g_iniFile, 'Internet', 'DownloadProxyUser', $g_dlProxyUser)
	IniWrite($g_iniFile, 'Internet', 'DownloadProxyPassword', $g_dlProxyPassword)
	IniWrite($g_iniFile, 'Internet', 'DownloadAccelEnabled', $g_dlAccelEnabled)
	IniWrite($g_iniFile, 'Internet', 'DownloadAccelSelected', $g_dlAccelSelected)
	IniWrite($g_iniFile, 'Internet', 'DownloadAccelList', _AccelJoinList($g_accelList))
	IniWrite($g_iniFile, 'Meta', 'ConfigVersion', '1')
	LogW('Settings written to: ' & $g_iniFile)
EndFunc