#include-once
; ---------------------------------------------------------------------------
; Download window and download execution
;
; The single window of GDownloader: download URL input, fixed download
; folder input, accelerator options, progress display and the Start/Pause
; control. A download URL dropped onto the window is recognized and filled
; into the URL field (drag & drop).
; ---------------------------------------------------------------------------
#include <GUIConstantsEx.au3>
#include <EditConstants.au3>
#include <WindowsConstants.au3>
#include <StaticConstants.au3>
#include <ComboConstants.au3>
#include "DragDropEvent.au3"

; ---------------------------------------------------------------------------
; Drag & drop (URL recognition)
; ---------------------------------------------------------------------------

; The window accepts OLE drag & drop via the DragDropEvent UDF (IDropTarget).
; This covers both drag sources:
;   - a URL dragged from a browser: the OLE data object carries the URL as
;     text (CF_UNICODETEXT), not as a file list;
;   - a file dragged from Explorer: the data object carries CF_HDROP.
; The old WM_DROPFILES mechanism only ever saw file drops (and was registered
; on a null handle), so it was replaced by this.

; Initialize OLE and register the window as a drop target. The four drag
; messages are dispatched to _DlOnDragDrop (registered below).
Func _DlEnableDrop($form)
	DragDropEvent_Startup()
	DragDropEvent_Register($form)
	GUIRegisterMsg($WM_DRAGENTER, '_DlOnDragDrop')
	GUIRegisterMsg($WM_DRAGOVER, '_DlOnDragDrop')
	GUIRegisterMsg($WM_DRAGLEAVE, '_DlOnDragDrop')
	GUIRegisterMsg($WM_DROP, '_DlOnDragDrop')
EndFunc

; Drag message handler. On $WM_DROP the dropped data is recognized: text (a
; URL dragged from a browser) or files (a file dragged from Explorer). The
; drag cursor shows "copy" while the drag is over the window.
Func _DlOnDragDrop($hWnd, $iMsg, $wParam, $lParam)
	#forceref $hWnd, $lParam

	Switch $iMsg
		Case $WM_DRAGENTER, $WM_DRAGOVER, $WM_DROP
			; Accept the drag for all three: returning $DROPEFFECT_NONE from
			; DRAGOVER would make OLE cancel the drop, so DROP would never
			; fire. The data is only read on $WM_DROP.
			If $iMsg = $WM_DROP Then
				Local $text = ''
				If DragDropEvent_IsText($wParam) Then
					$text = DragDropEvent_GetText($wParam)
				ElseIf DragDropEvent_IsFile($wParam) Then
					; File drop: join the dropped paths; _DlHandleDrop extracts
					; a URL from the text (a plain file path carries none, so
					; this ends in the "not a URL" hint).
					$text = StringReplace(DragDropEvent_GetFile($wParam), '|', @CRLF)
				EndIf
				_DlHandleDrop($text)
			EndIf
			Return $DROPEFFECT_COPY

		Case $WM_DRAGLEAVE
			Return 0
	EndSwitch
	Return $DROPEFFECT_NONE
EndFunc

; Extract the first http(s) URL from $text. Trailing punctuation that is
; unlikely to be part of a URL is trimmed. Returns '' when there is none.
Func _DlExtractUrl($text)
	Local $m = StringRegExp($text, '(?i)https?://[^\s<>"''|]+', 1)
	If @error Then Return ''
	Local $url = $m[0]
	While StringLen($url) > 0 And StringInStr('.,;:!?)]}>\*_`''"', StringRight($url, 1)) > 0
		$url = StringLeft($url, StringLen($url) - 1)
	WEnd
	If StringLen($url) < 9 Then Return ''
	Return $url
EndFunc

; Derive the file name from a download URL: the last path segment, with the
; query string removed. Invalid file-name characters are replaced with '_'.
; Returns '' when the URL carries no usable file name.
Func _DlFileNameFromUrl($url)
	Local $path = $url
	; Drop the query and fragment.
	$path = StringRegExpReplace($path, '[?#].*$', '')
	$path = StringRegExpReplace($path, '/+$', '')
	Local $name = StringRegExpReplace($path, '^.*[\\/]', '')
	$name = StringStripWS($name, 3)
	If $name = '' Then Return ''
	$name = StringRegExpReplace($name, '[\\:*?"<>|]', '_')
	Return $name
EndFunc

; Handle a drop: recognize a download URL in the dropped text and fill it
; into the URL field. Items without a URL (e.g. a local file) are rejected
; with a hint (the program only downloads). $text is the dropped text (a URL
; from a browser) or the dropped file paths (from Explorer).
; While a download is running no new URL is accepted: the field is filled
; neither by drag & drop nor by typing (it is locked), so the running
; download cannot be disturbed; the drop is rejected with a hint.
Func _DlHandleDrop($text)
	If $g_dlState = 'running' Then
		LogW('Drop rejected: a download is running (' & StringLeft($text, 200) & ')')
		MsgBox($MB_ICONINFORMATION, 'GDownloader', T('A download is running; new URLs are not accepted until it finishes or is paused.', '下载进行中，完成或暂停前不接受新的下载地址。'))
		Return True
	EndIf

	Local $url = _DlExtractUrl($text)

	If $url = '' Then
		LogW('Dropped item is not a download URL: ' & StringLeft($text, 200))
		MsgBox($MB_ICONINFORMATION, 'GDownloader', $g_tDropNotUrl)
		Return True
	EndIf

	GUICtrlSetData($g_dlEdtUrl, $url)
	LogW('Dropped download URL recognized: ' & $url)

	; Reset the previous download's state: hide the progress value/bar and the
	; "Open file" button, so the window shows a clean "ready" state for the
	; new URL (the progress area reappears when Start is clicked, see
	; _DlStartDownload). The "Progress:" label stays visible.
	_DlHideOpenFile()
	GUICtrlSetState($g_dlCompleteValue, $GUI_HIDE)
	GUICtrlSetState($g_dlProgress, $GUI_HIDE)
	Return True
EndFunc

; ---------------------------------------------------------------------------
; Progress
; ---------------------------------------------------------------------------

; Progress callback used by NetDownload / NetDownloadSegmented. Returns False
; to cancel. While the download runs it also pumps the window's message loop:
; the Pause button sets $g_dlPauseRequested (the transfer loop notices it and
; exits with error 11), and closing the window pauses the download and exits
; (the "Pausing, please wait..." flow).
Func DownloadProgress($received, $total)
	Local $completed = -1
	Local $msg = 0
	Local $speedText = ''
	Local $now = 0
	Local $dt = 0
	Local $inst = 0

	; Smoothed download speed: sample the byte counter about once per second
	; and keep an exponential moving average so the display stays stable.
	$now = TimerInit()
	If $g_downloadSpeedTimer = 0 Then
		$g_downloadSpeedTimer = $now
		$g_downloadSpeedBytes = $received
	Else
		$dt = TimerDiff($g_downloadSpeedTimer)
		If $dt >= 500 Then
			$inst = ($received - $g_downloadSpeedBytes) * 1000 / $dt
			If $g_downloadSpeed = 0 Then
				$g_downloadSpeed = $inst
			Else
				$g_downloadSpeed = $g_downloadSpeed * 0.5 + $inst * 0.5
			EndIf
			$g_downloadSpeedTimer = $now
			$g_downloadSpeedBytes = $received
		EndIf
	EndIf
	$speedText = FormatSpeed($g_downloadSpeed)

	If $total > 0 Then
		$completed = Round($received / $total * 100)
		If $completed > 100 Then $completed = 100
	Else
		$completed = -1
	EndIf

	If $completed <> $g_downloadLastPercent Or $speedText <> $g_downloadLastSpeedText Then
		If $completed >= 0 Then
			; "45 %  ·  3.2 MB/s  ·  12.5 MB / 100.0 MB": the size part is
			; only shown when the HEAD probe learned the total ($g_dlProbedSize).
			Local $sizeText = ''
			If $g_dlProbedSize > 0 Then $sizeText = '  ·  ' & FormatFileSize($received) & ' / ' & FormatFileSize($g_dlProbedSize)
			GUICtrlSetData($g_dlCompleteValue, $completed & ' %' & $speedText & $sizeText)
			GUICtrlSetData($g_dlProgress, $completed)
		Else
			GUICtrlSetData($g_dlCompleteValue, Round($received / 1048576, 1) & ' MB' & $speedText)
		EndIf
		$g_downloadLastPercent = $completed
		$g_downloadLastSpeedText = $speedText
	EndIf

	; Pump the window's messages while the transfer runs so the Pause button,
	; the Open folder button and the window close work during the download.
	; The transfer loop checks $g_netPause / $g_dlPauseRequested and exits
	; when they are set.
	$msg = GUIGetMsg()
	_HandleLinkClick($msg)
	If $msg = $g_dlOpenFolderButton Then _DlOpenFolder()
	If $msg = $g_dlStartButton And $g_dlState = 'running' Then
		; Pause clicked: the transfer loop notices $g_netPause and exits.
		LogW('Download paused by user (Pause button)')
		$g_dlPauseRequested = True
		$g_netPause = True
	EndIf
	If $msg = $GUI_EVENT_CLOSE Then
		; Window closed during the download: stop and exit (the caller checks
		; $g_dlCloseRequested after the transfer).
		LogW('Download window closed during transfer; pausing and exiting')
		$g_dlPauseRequested = True
		$g_dlCloseRequested = True
		$g_netPause = True
	EndIf
	Return True
EndFunc

; Pump hook for the HEAD probe (see _AccelHeadRequest): closing the window
; during the probe pauses the download and exits; the Pause button stops the
; probe and returns the window to the paused state. Without this hook, clicks
; during the probe would be consumed by the pump and ignored.
Func _ProbePumpHook($msg)
	If $msg = $g_dlOpenFolderButton Then _DlOpenFolder()
	If $msg = $GUI_EVENT_CLOSE Then
		LogW('Download window closed during the probe; pausing and exiting')
		$g_dlPauseRequested = True
		$g_dlCloseRequested = True
		$g_netAbort = True
	EndIf
	If $msg = $g_dlStartButton And $g_dlState = 'running' Then
		; Pause clicked during the probe: stop the probe and go back to the
		; paused state (the caller checks $g_dlPauseRequested after the probe).
		LogW('Download paused by user (Pause button) during the probe')
		$g_dlPauseRequested = True
		$g_netPause = True
		$g_netAbort = True
	EndIf
EndFunc

; Pump hook for the live size probe (see _DlLiveProbe): closing the window
; during the probe aborts it and sets $g_dlProbeAborted, so the message loop
; exits right after the probe returns.
Func _LiveProbePumpHook($msg)
	If $msg = $GUI_EVENT_CLOSE Then
		LogW('Download window closed during the live size probe; aborting')
		$g_netAbort = True
		$g_dlProbeAborted = True
	EndIf
EndFunc

; Live size probe: HEAD request for $url while the user types the URL, so
; the file size shows up next to the file name input before the download
; starts. The result is only applied when the URL field still holds $url
; (the user may have changed it meanwhile). The probe pumps GUI messages
; (see _NetHeadRequest), so the window stays responsive; closing the window
; aborts it ($g_dlProbeAborted). A failed probe or a server without
; Content-Length simply leaves the size label empty.
Func _DlLiveProbe($url)
	Local $err = 0

	$g_netAbort = False
	$g_pumpGuiHook = '_LiveProbePumpHook'
	_AccelHeadRequest($url, 8)
	$err = @error
	$g_pumpGuiHook = ''
	If $g_dlProbeAborted Then Return

	; Apply only when the URL field still holds the probed URL.
	If StringStripWS(GUICtrlRead($g_dlEdtUrl), 3) = $url Then
		If $err = 0 Then
			$g_dlProbedUrl = $url
			If $g_netHeadSize > 0 Then
				$g_dlProbedSize = $g_netHeadSize
				LogW('Live size probe: ' & $g_netHeadSize & ' bytes')
			Else
				$g_dlProbedSize = 0
			EndIf
			; Content-Disposition filename: the server's own name for the
			; file, more reliable than the URL-derived one (e.g. for
			; .../file.zip/download links). Applied by _DlUpdateFileName
			; unless the user has edited the field.
			$g_dlProbedFilename = $g_netHeadFilename
			If $g_dlProbedFilename <> '' Then LogW('Live probe filename (Content-Disposition): ' & $g_dlProbedFilename)
		Else
			$g_dlProbedUrl = ''
			$g_dlProbedSize = 0
			$g_dlProbedFilename = ''
		EndIf
		_DlUpdateFileName()
	EndIf
EndFunc

; Run the pending live probe now (if any) and handle a window close during
; it. Shared by the debounced path (600 ms of a stable URL) and the immediate
; path (a pasted or dropped URL is complete at once, no need to wait).
; While the probe is in flight the file name and size fields show a
; "detecting" placeholder (see _DlShowDetecting / _DlHideDetecting).
Func _DlFireProbe()
	Local $probeUrl = $g_dlProbePendingUrl
	$g_dlProbePendingUrl = ''
	_DlShowDetecting()
	_DlLiveProbe($probeUrl)
	_DlHideDetecting()
	If $g_dlProbeAborted Then
		; The window was closed during the probe: exit now.
		_DlSaveProgressOnExit()
		GUIDelete($g_dlForm)
		$g_dlForm = 0
		_ClearLinkRegistry()
		okExit()
	EndIf
EndFunc

; Show the "detecting" placeholder while a live probe is in flight: the file
; name input gets the placeholder text in a grey (background-like) colour and
; is disabled (the result is about to replace it, so typing would be lost);
; the size label gets the same text (it is already grey). The placeholder is
; recorded as the program's own value, so the user-edit detection does not
; treat it as an edit.
Func _DlShowDetecting()
	_DlSetFileName($g_tDetecting)
	GUICtrlSetColor($g_dlEdtFileName, 0x999999)
	GUICtrlSetState($g_dlEdtFileName, $GUI_DISABLE)
	GUICtrlSetData($g_dlFileSizeValue, $g_tDetecting)
EndFunc

; Leave the "detecting" state: the file name input is re-enabled, its colour
; goes back to normal and the fields are refreshed from the current URL and
; the probe result (see _DlUpdateFileName). Called when the probe finishes
; and when the URL changes while a probe is pending (the placeholder no
; longer belongs to the new URL).
Func _DlHideDetecting()
	GUICtrlSetState($g_dlEdtFileName, $GUI_ENABLE)
	GUICtrlSetColor($g_dlEdtFileName, 0x000000)
	_DlUpdateFileName()
EndFunc

; Human-readable speed: "  ·  3.2 MB/s", or '' while the speed is unknown.
Func FormatSpeed($bytesPerSec)
	If $bytesPerSec <= 0 Then Return ''
	Local $value = $bytesPerSec
	Local $unit = 'B/s'
	If $value >= 1073741824 Then
		$value /= 1073741824
		$unit = 'GB/s'
	ElseIf $value >= 1048576 Then
		$value /= 1048576
		$unit = 'MB/s'
	ElseIf $value >= 1024 Then
		$value /= 1024
		$unit = 'KB/s'
	EndIf
	Return '  ·  ' & Round($value, 1) & ' ' & $unit
EndFunc

; Human-readable file size ("102.3 MB"), or '' when unknown.
Func FormatFileSize($bytes)
	If $bytes <= 0 Then Return ''
	Local $value = $bytes
	Local $unit = 'B'
	If $value >= 1073741824 Then
		$value /= 1073741824
		$unit = 'GB'
	ElseIf $value >= 1048576 Then
		$value /= 1048576
		$unit = 'MB'
	ElseIf $value >= 1024 Then
		$value /= 1024
		$unit = 'KB'
	EndIf
	Return Round($value, 1) & ' ' & $unit
EndFunc

; Reset the speed sampling state (called before each download attempt).
Func ResetDownloadSpeed()
	$g_downloadSpeedTimer = 0
	$g_downloadSpeedBytes = 0
	$g_downloadSpeed = 0
	$g_downloadLastSpeedText = ''
EndFunc

; ---------------------------------------------------------------------------
; Link helpers (clickable addresses)
; ---------------------------------------------------------------------------

Global $g_linkColor = 0x0000CC       ; Link text color (blue)
Global $g_linkUnderline = 4          ; GUICtrlSetFont weight: 4 = underline
Global $g_linkCursor = 32649         ; IDC_HAND
Global $g_linkRegistry[0][2]         ; [control id, url] of every live link
Global $g_linkLastClick = 0          ; TimerInit() of the last link activation

; Dispatch a GUI message against the link registry: when $msg is the control
; id of a registered link, open its URL. Returns True when the message was a
; link click, so callers can skip their own handling.
Func _HandleLinkClick($msg)
	Local $i = 0
	For $i = 0 To UBound($g_linkRegistry) - 1
		If $g_linkRegistry[$i][0] = $msg Then
			_OpenUrl($g_linkRegistry[$i][1])
			Return True
		EndIf
	Next
	Return False
EndFunc

; Drop all registered links. Called when the window is closed, so the
; registry only ever holds the links currently on screen.
Func _ClearLinkRegistry()
	ReDim $g_linkRegistry[0][2]
EndFunc

; Open a link in the default browser. The debounce also stops the
; STN_CLICKED/STN_DBLCLK pair of a double click from opening two tabs.
Func _OpenUrl($url)
	If $url = '' Then Return
	Local $now = TimerInit()
	If $g_linkLastClick <> 0 And TimerDiff($g_linkLastClick) < 1200 Then Return
	$g_linkLastClick = $now
	LogW('Opening link: ' & $url)
	ShellExecute($url)
EndFunc

; Set the application icon on a window. The compiled exe carries the icon
; (embedded by build.ps1 via Aut2Exe /icon); GUISetIcon loads it from the exe
; itself. Fallback: gdownloader.ico next to the exe (or next to the script
; when running uncompiled). When neither works the window keeps the default
; AutoIt icon.
Func _SetWindowIcon($form)
	GUISetIcon(@ScriptFullPath, 0, $form)
	If @error Then
		Local $ico = @ScriptDir & '\gdownloader.ico'
		If FileExists($ico) Then GUISetIcon($ico, 0, $form)
	EndIf
EndFunc

; Error message window used instead of MsgBox, so an address inside the text
; can be clicked. It has its own fixed size (independent of
; the compact main window) because error messages can be long.
; $backButton: True shows a "Back" button (the window returns to the main
; window so the settings can be fixed and the download retried); False (the
; default) shows "Close" (the caller exits after the window closes).
Func ShowLinkMessage($title, $msg, $backButton = False)
	Local $form = GUICreate($title, 560, 640)
	_SetWindowIcon($form)
	GUISetFont($g_fontSize, 400, 0, $g_fontName)
	Local $edit = GUICtrlCreateEdit(StringRegExpReplace($msg, "\r?\n", @CRLF), 12, 12, 536, 576, BitOR($ES_MULTILINE, $ES_AUTOVSCROLL, $ES_AUTOHSCROLL, $ES_READONLY, $ES_WANTRETURN, $WS_HSCROLL, $WS_VSCROLL))
	Local $btn = GUICtrlCreateButton($backButton ? $g_tBackButton : $g_tCloseButton, 462, 600, 86, 30, $WS_GROUP)
	Local $message = 0

	GUISetState(@SW_SHOW, $form)
	WinActivate($form)
	While True
		$message = GUIGetMsg()
		If $message = $GUI_EVENT_CLOSE Or $message = $btn Then ExitLoop
	WEnd
	GUIDelete($form)
	_ClearLinkRegistry()
EndFunc

; ---------------------------------------------------------------------------
; Main window
; ---------------------------------------------------------------------------

; The single window of GDownloader. It runs its own message loop and exits
; the program (okExit) on every close path; it never returns.
Func ShowDownloadWindow()
	Local $msg = 0

	; -- Window layout (560x420, Microsoft YaHei 10pt) -------------------------
	; Label column: x=12, width 76. Input column: x=92, width 456 (right edge
	; 548, aligned with the browse button and the action buttons).
	;  12  14  URL label + input (same line)
	;  12  48  file name label + editable input (same line)
	;  12  84  file size label + value (same line)
	;  12 116  folder label + input + browse button (428 116, width 120)
	;  12 156  download proxy checkbox + address input
	;  12 190  accelerator checkbox + drop-down + site link
	;  12 224  custom accelerator checkbox + input
	;  12 256  download threads label + input
	;  12 294  progress label + value (hidden until a download runs)
	;  12 320  progress bar (hidden until a download runs)
	;  176 366 open file button (visible only after a completed download)
	;  302 366 open folder button (always visible)
	;  428 366 start/pause button
	;  All three action buttons share the same width ($g_btnW = 120); short
	;  labels are padded with spaces in lang.au3 so they fill the button.
	; ------------------------------------------------------------------------
	$g_dlForm = GUICreate($g_tFormTitle, $g_winW, $g_winH)
	_SetWindowIcon($g_dlForm)
	; One font for the whole window: Chinese and Latin glyphs share the same
	; family and size, so the input fields match the Chinese labels.
	GUISetFont($g_fontSize, 400, 0, $g_fontName)

	; URL row: label left, input right (same line). The URL field always
	; starts empty (the URL is not persisted).
	GUICtrlCreateLabel($g_tUrlLabel, 12, 16, 76, 20)
	$g_dlEdtUrl = GUICtrlCreateInput('', 92, 14, 456, 26)
	GUICtrlSetTip($g_dlEdtUrl, T('Download URL (http/https).' & @CRLF & 'A URL dropped onto the window is recognized too.', '下载地址（http/https）。' & @CRLF & '拖放到窗口的下载地址也会被识别。'))

	; File name row: label left, editable input right (same line), pre-filled
	; with the name derived from the URL (see _DlUpdateFileName); the user may
	; override it before Start.
	GUICtrlCreateLabel($g_tFileNameLabel, 12, 50, 76, 20)
	$g_dlEdtFileName = GUICtrlCreateInput('', 92, 48, 456, 26)
	GUICtrlSetTip($g_dlEdtFileName, $g_tFileNameTip)

	; File size row: label left, probed size right (same line). The size is
	; filled by the live HEAD probe (see _DlLiveProbe) and by the probe of
	; the running download.
	GUICtrlCreateLabel($g_tFileSizeLabel, 12, 84, 76, 20)
	$g_dlFileSizeValue = GUICtrlCreateLabel('', 92, 84, 456, 20)
	GUICtrlSetColor($g_dlFileSizeValue, 0x666666)

	; Folder row: label left, input + browse button right (same line).
	GUICtrlCreateLabel($g_tPathLabel, 12, 118, 76, 20)
	$g_dlEdtPath = GUICtrlCreateInput($g_downloadPath, 92, 116, 330, 26)
	GUICtrlSetTip($g_dlEdtPath, T('The fixed download folder. Leave empty to download into the folder of GDownloader.exe. The file name is derived from the URL and can be edited in the file name field.', '固定的下载文件夹。留空则下载到 GDownloader.exe 所在目录。文件名称从下载地址自动推导，可在"文件名称"框中修改。'))
	$g_dlBrowseButton = GUICtrlCreateButton($g_tBrowseButton, 428, 116, $g_btnW, 26)
	GUICtrlSetTip($g_dlBrowseButton, T('Select the download storage folder', '选择下载存储文件夹'))

	; Download proxy row: checkbox + address input + account button (same
	; line). The checkbox is sized to the longest label in the three proxy
	; rows ("自定义加速代理：", ~118px) plus a small margin (width 130); the
	; input starts right after it. The input is shortened (right edge 422)
	; to make room for the account button, which uses the shared button
	; width ($g_btnW = 120) at x=428..548 (same position and size as the
	; browse button above).
	$g_dlChkProxy = GUICtrlCreateCheckbox($g_tProxyLabel & $g_tColon, 12, 156, 130, 22)
	$g_dlEdtProxy = GUICtrlCreateInput($g_dlProxyServer, 146, 154, 276, 26)
	GUICtrlSetTip($g_dlChkProxy, T('Use a proxy for the download. The download needs both connectivity and speed.', '下载使用的网络代理。下载既要通，也要速度快。'))
	GUICtrlSetTip($g_dlEdtProxy, T('Proxy address. HTTP: http://127.0.0.1:7890 - SOCKS5: socks5://127.0.0.1:1080', '代理地址。HTTP：http://127.0.0.1:7890；SOCKS5：socks5://127.0.0.1:1080'))
	; Account button: opens the account dialog. Grey "User auth" when no
	; account is set, dark green "Account set" when one is (see
	; _DlUpdateAuthButton). Same width as the other buttons ($g_btnW).
	$g_dlAuthButton = GUICtrlCreateButton($g_tAuthButton, 428, 154, $g_btnW, 26)
	GUICtrlSetTip($g_dlAuthButton, T('Set the account (user name and password) for the proxy. Proxies without authentication need nothing here.', '设置代理的账号（用户名和密码）。不需要认证的代理无需设置。'))
	_DlUpdateAuthButton()

	; Accelerator row: checkbox + drop-down + site link (same line).
	$g_dlChkAccel = GUICtrlCreateCheckbox($g_tAccelLabel & $g_tColon, 12, 190, 130, 22)
	Local $lblAccelSite = GUICtrlCreateLabel($ACCEL_SITE, 396, 192, 152, 20, $SS_NOTIFY)
	GUICtrlSetColor($lblAccelSite, $g_linkColor)
	GUICtrlSetFont($lblAccelSite, $g_fontSize, 400, $g_linkUnderline, $g_fontName)
	GUICtrlSetCursor($lblAccelSite, $g_linkCursor)
	GUICtrlSetTip($lblAccelSite, $ACCEL_SITE & @CRLF & @CRLF & $g_tAccelSiteTip)
	Local $nLink = UBound($g_linkRegistry)
	ReDim $g_linkRegistry[$nLink + 1][2]
	$g_linkRegistry[$nLink][0] = $lblAccelSite
	$g_linkRegistry[$nLink][1] = $ACCEL_SITE
	$g_dlCboAccel = GUICtrlCreateCombo('', 146, 188, 230, 240, BitOR($CBS_DROPDOWNLIST, $WS_VSCROLL))
	GUICtrlSetData($g_dlCboAccel, _AccelJoinList($g_accelDefaults), $g_dlAccelSelected)
	GUICtrlSetTip($g_dlChkAccel, T('Rewrite GitHub download links with a built-in accelerator (faster downloads).', '用内置加速代理改写 GitHub 下载链接（加快下载速度）。'))
	GUICtrlSetTip($g_dlCboAccel, T('The built-in accelerator to use when "accelerator" is ticked.', '勾选"加速代理"时使用的内置加速代理。'))

	; Custom accelerator row: checkbox + input (same line).
	$g_dlChkAccelCustom = GUICtrlCreateCheckbox($g_tAccelCustomLabel & $g_tColon, 12, 224, 130, 22)
	$g_dlEdtAccelCustom = GUICtrlCreateInput($g_dlAccelCustom, 146, 222, 402, 26)
	GUICtrlSetTip($g_dlChkAccelCustom, T('Use your own accelerator address (tried first when the built-in option is also ticked).', '使用自己的加速代理地址（若同时勾选内置加速，则优先尝试）。'))
	GUICtrlSetTip($g_dlEdtAccelCustom, T('Custom accelerator address, e.g. https://gh.example.com/', '自定义加速代理地址，例如 https://gh.example.com/'))

	; Download threads row: label + numeric input (same line). The value is
	; the segment count of a segmented download (1 = single connection);
	; validated and applied when Start is clicked (see _DlReadNetSettings).
	GUICtrlCreateLabel($g_tSegmentsLabel & $g_tColon, 12, 258, 110, 20)
	$g_dlEdtSegments = GUICtrlCreateInput($g_downloadSegments, 126, 256, 80, 26)
	GUICtrlSetTip($g_dlEdtSegments, T('Number of parallel download threads (segments). 1 = single connection. Valid range: 1-16; invalid values fall back to the default.', '并行下载线程数（分段数）。1 = 单连接下载。有效范围 1-16，非法值回退默认值。'))

	; Progress row: the "Progress:" label is always visible; the value and the
	; bar appear when a download runs (see _DlStartDownload).
	$g_dlProgressLabel = GUICtrlCreateLabel($g_tStatusCompleteLabel & $g_tColon, 12, 294, 110, 20)
	$g_dlCompleteValue = GUICtrlCreateLabel('', 126, 294, 422, 20)
	$g_dlProgress = GUICtrlCreateProgress(12, 320, 536, 18)
	GUICtrlSetState($g_dlCompleteValue, $GUI_HIDE)
	GUICtrlSetState($g_dlProgress, $GUI_HIDE)

	; Buttons.
	; Open file: shown only after a download completes; hidden again as soon
	; as a new URL is typed or dropped (see the message loop and _DlHandleDrop).
	$g_dlOpenFileButton = GUICtrlCreateButton($g_tOpenFileButton, 176, 366, $g_btnW, 30, $WS_GROUP)
	GUICtrlSetTip($g_dlOpenFileButton, T('Open the file that was just downloaded', '打开刚刚下载的文件'))
	GUICtrlSetState($g_dlOpenFileButton, $GUI_DISABLE)
	GUICtrlSetState($g_dlOpenFileButton, $GUI_HIDE)
	$g_dlOpenFolderButton = GUICtrlCreateButton($g_tOpenFolderButton, 302, 366, $g_btnW, 30, $WS_GROUP)
	$g_dlStartButton = GUICtrlCreateButton($g_tStartButton, 428, 366, $g_btnW, 30, $WS_GROUP)
	GUICtrlSetTip($g_dlOpenFolderButton, T('Open the download folder (the folder of GDownloader.exe when no path is set)', '打开下载文件夹（未设置路径时为 GDownloader.exe 所在目录）'))
	GUICtrlSetTip($g_dlStartButton, T('Start the download. While running it becomes Pause.', '开始下载。下载中变为"暂停"。'))
	; The Open folder button is always visible; the window is closed via the
	; title bar (or the X button) at any time.

	; Restore the saved proxy/accelerator combination into the controls.
	If $g_dlProxyEnabled = 'yes' Then
		GUICtrlSetState($g_dlChkProxy, $GUI_CHECKED)
		GUICtrlSetState($g_dlEdtProxy, $GUI_ENABLE)
	Else
		GUICtrlSetState($g_dlEdtProxy, $GUI_DISABLE)
	EndIf
	; The account button follows the proxy checkbox like the input does.
	If $g_dlProxyEnabled = 'yes' Then
		GUICtrlSetState($g_dlAuthButton, $GUI_ENABLE)
	Else
		GUICtrlSetState($g_dlAuthButton, $GUI_DISABLE)
	EndIf
	If $g_dlAccelEnabled = 'yes' Then
		GUICtrlSetState($g_dlChkAccel, $GUI_CHECKED)
		GUICtrlSetState($g_dlCboAccel, $GUI_ENABLE)
	Else
		GUICtrlSetState($g_dlCboAccel, $GUI_DISABLE)
	EndIf
	If $g_dlAccelCustomEnabled = 'yes' Then
		GUICtrlSetState($g_dlChkAccelCustom, $GUI_CHECKED)
		GUICtrlSetState($g_dlEdtAccelCustom, $GUI_ENABLE)
	Else
		GUICtrlSetState($g_dlEdtAccelCustom, $GUI_DISABLE)
	EndIf

	; Drag & drop: a dropped download URL is recognized and filled in.
	_DlEnableDrop($g_dlForm)

	; The window always opens in the clean idle state (no URL, progress area
	; hidden). An interrupted download found at startup (Main's
	; _NetSegProgressFind) is not resumed automatically: the user clicks
	; Start with the same URL and the transfer continues from the saved
	; per-segment progress.
	$g_dlLastUrlText = StringStripWS(GUICtrlRead($g_dlEdtUrl), 3)

	GUISetState(@SW_SHOW, $g_dlForm)
	WinActivate($g_dlForm)

	LogW('Download window opened')

	; -- Window message loop ----------------------------------------------------
	While True
		$msg = GUIGetMsg()
		; A new URL (typed or dropped) invalidates the "Open file" button:
		; hide it as soon as the field text changes. The file name input
		; follows the URL too (re-derived from the new URL), and a live
		; size probe is scheduled (debounced, see below).
		Local $urlNow = StringStripWS(GUICtrlRead($g_dlEdtUrl), 3)
		If $urlNow <> $g_dlLastUrlText Then
			; Paste/drop detection: a jump of more than 10 characters in one
			; loop pass means the whole URL arrived at once (Ctrl+V or a drag
			; & drop), not typed character by character. Such a URL is complete
			; the moment it lands, so the probe fires immediately instead of
			; waiting for the debounce.
			Local $urlJump = StringLen($urlNow) - StringLen($g_dlLastUrlText)
			$g_dlLastUrlText = $urlNow
			_DlHideOpenFile()
			; A new URL invalidates the previous probe: its size and
			; Content-Disposition filename no longer belong to this URL.
			$g_dlProbedUrl = ''
			$g_dlProbedSize = 0
			$g_dlProbedFilename = ''
			; A new URL also resets the "user edited" flag: the field is
			; about to be re-filled from the new URL, and any later probe
			; result may overwrite it again.
			$g_dlFileNameEdited = False
			; If the previous probe is still showing its placeholder (the
			; field is disabled), leave that state first so the new derived
			; name is visible and editable.
			_DlHideDetecting()
			$g_dlProbePendingUrl = $urlNow
			$g_dlProbeTimer = TimerInit()
			If $urlJump > 10 Then _DlFireProbe()
		EndIf
		; User edit detection: when the file name input differs from the last
		; value the program wrote, the user is editing it. Remember that so
		; the live probe's Content-Disposition filename does not overwrite
		; the user's choice (see _DlLiveProbe). A URL change resets the flag
		; (a new URL means a new derived name is expected).
		Local $fnNow = GUICtrlRead($g_dlEdtFileName)
		If $fnNow <> $g_dlFileNameLastSet Then $g_dlFileNameEdited = True
		; Debounced live size probe: once the URL has been stable for 600 ms,
		; probe the file size (HEAD) so it shows up next to the file name
		; input before the download starts. A pasted/dropped URL skips the
		; wait (see _DlFireProbe above).
		If $g_dlProbePendingUrl <> '' And TimerDiff($g_dlProbeTimer) >= 600 Then _DlFireProbe()
		If $msg = 0 Then
			Sleep(20)
			ContinueLoop
		EndIf
		If _HandleLinkClick($msg) Then ContinueLoop

		Switch $msg
			Case $g_dlStartButton
				; After a download completes the state returns to 'idle' (the
				; completion message stays visible), so clicking Start simply
				; begins the next download; the window is only closed via the
				; title bar or the close path below.
				If $g_dlState = 'idle' Or $g_dlState = 'paused' Then _DlStartDownload()

			Case $g_dlOpenFileButton
				_DlOpenFile()

			Case $g_dlOpenFolderButton
				_DlOpenFolder()

			Case $g_dlBrowseButton
				_DlBrowseFolder()

			Case $g_dlChkProxy
				; Toggle the proxy input and the account button based on the
				; checkbox.
				If GUICtrlRead($g_dlChkProxy) = $GUI_CHECKED Then
					GUICtrlSetState($g_dlEdtProxy, $GUI_ENABLE)
					GUICtrlSetState($g_dlAuthButton, $GUI_ENABLE)
				Else
					GUICtrlSetState($g_dlEdtProxy, $GUI_DISABLE)
					GUICtrlSetState($g_dlAuthButton, $GUI_DISABLE)
				EndIf

			Case $g_dlAuthButton
				_DlAuthDialog()

			Case $g_dlChkAccel
				If GUICtrlRead($g_dlChkAccel) = $GUI_CHECKED Then
					GUICtrlSetState($g_dlCboAccel, $GUI_ENABLE)
				Else
					GUICtrlSetState($g_dlCboAccel, $GUI_DISABLE)
				EndIf

			Case $g_dlChkAccelCustom
				If GUICtrlRead($g_dlChkAccelCustom) = $GUI_CHECKED Then
					GUICtrlSetState($g_dlEdtAccelCustom, $GUI_ENABLE)
				Else
					GUICtrlSetState($g_dlEdtAccelCustom, $GUI_DISABLE)
				EndIf

			Case $GUI_EVENT_CLOSE
				; Closing while idle/paused: save progress (if any) and exit.
				; (Closing while running is handled by DownloadProgress, which
				; sets $g_dlCloseRequested; the Start handler exits after the
				; transfer stops.)
				_DlSaveProgressOnExit()
				GUIDelete($g_dlForm)
				$g_dlForm = 0
				_ClearLinkRegistry()
				okExit()
		EndSwitch
	WEnd
EndFunc

; Read the download proxy/accelerator combination from the window controls
; into the globals and persist it. Called when the user clicks Start.
Func _DlReadNetSettings()
	$g_dlProxyEnabled = CheckboxValue($g_dlChkProxy)
	$g_dlProxyServer = StringStripWS(GUICtrlRead($g_dlEdtProxy), 3)
	$g_dlAccelEnabled = CheckboxValue($g_dlChkAccel)
	$g_dlAccelSelected = GUICtrlRead($g_dlCboAccel)
	$g_dlAccelCustomEnabled = CheckboxValue($g_dlChkAccelCustom)
	$g_dlAccelCustom = _AccelNormalize(GUICtrlRead($g_dlEdtAccelCustom))
	; Download thread count: validate (integer 1-16); an invalid value falls
	; back to the default (4) and the field is corrected.
	Local $seg = Number(StringStripWS(GUICtrlRead($g_dlEdtSegments), 3))
	If $seg < 1 Or $seg > 16 Or $seg <> Int($seg) Then
		$seg = 4
		GUICtrlSetData($g_dlEdtSegments, $seg)
	EndIf
	$g_downloadSegments = Int($seg)
	SaveSettings()
EndFunc

Func CheckboxValue($ctrl)
	If GUICtrlRead($ctrl) = $GUI_CHECKED Then Return 'yes'
	Return 'no'
EndFunc

; ---------------------------------------------------------------------------
; Proxy account (user authentication)
; ---------------------------------------------------------------------------

; Account button colours. AutoIt colours are BGR, so dark green RGB
; (27, 110, 60) is 0x3C6E1B. The "set" state uses a dark green background
; with white text; the "unset" state keeps the default button face.
Global Const $g_authBtnBgSet = 0x3C6E1B
Global Const $g_authBtnFgSet = 0xFFFFFF
Global Const $g_authBtnBg = 0xF0F0F0
Global Const $g_authBtnFg = 0x000000

; Refresh the account button from $g_dlProxyUser: dark green "Account set"
; when a user name is set, grey "User auth" otherwise.
Func _DlUpdateAuthButton()
	If $g_dlAuthButton = 0 Then Return
	If $g_dlProxyUser <> '' Then
		GUICtrlSetData($g_dlAuthButton, $g_tAuthButtonSet)
		GUICtrlSetBkColor($g_dlAuthButton, $g_authBtnBgSet)
		GUICtrlSetColor($g_dlAuthButton, $g_authBtnFgSet)
	Else
		GUICtrlSetData($g_dlAuthButton, $g_tAuthButton)
		GUICtrlSetBkColor($g_dlAuthButton, $g_authBtnBg)
		GUICtrlSetColor($g_dlAuthButton, $g_authBtnFg)
	EndIf
EndFunc

; Proxy account dialog: user name + password (masked) input and OK/Cancel.
; The fields are pre-filled with the saved account. OK with both fields
; empty clears the account (the proxy then connects without
; authentication); OK with a user name saves the account and turns the main
; window's button dark green. Cancel keeps everything unchanged. The dialog
; is modal to the main window (the main window is disabled while it is
; open). Note: the dialog is created without a parent handle (GUICreate's
; parent parameter is unreliable in this AutoIt build); modality comes from
; disabling the main window instead. The dialog has a normal title bar and
; border (WS_CAPTION | WS_SYSMENU) so it is clearly a separate window.
Func _DlAuthDialog()
	Local $form = GUICreate($g_tAuthButton, 320, 190, -1, -1, BitOR($WS_CAPTION, $WS_SYSMENU, $DS_MODALFRAME))
	_SetWindowIcon($form)
	GUISetFont($g_fontSize, 400, 0, $g_fontName)

	GUICtrlCreateLabel(T('User name:', '账号：'), 16, 18, 60, 20)
	Local $edtUser = GUICtrlCreateInput($g_dlProxyUser, 84, 16, 220, 24)
	GUICtrlCreateLabel(T('Password:', '密码：'), 16, 54, 60, 20)
	Local $edtPass = GUICtrlCreateInput($g_dlProxyPassword, 84, 52, 220, 24, $ES_PASSWORD)

	GUICtrlSetTip($edtUser, T('The proxy account user name. Leave both fields empty for a proxy without authentication.', '代理账号的用户名。两个框都留空表示代理不需要认证。'))
	GUICtrlSetTip($edtPass, T('The proxy account password.', '代理账号的密码。'))

	Local $btnOk = GUICtrlCreateButton(T('OK', '确定'), 116, 148, 88, 30)
	Local $btnCancel = GUICtrlCreateButton(T('Cancel', '取消'), 212, 148, 88, 30)

	GUICtrlSetState($g_dlForm, $GUI_DISABLE)
	GUISetState(@SW_SHOW, $form)
	WinActivate($form)

	While True
		Switch GUIGetMsg()
			Case $btnOk
				Local $user = StringStripWS(GUICtrlRead($edtUser), 3)
				Local $pass = GUICtrlRead($edtPass)
				If $user = '' And $pass = '' Then
					; Both empty: no account (the proxy connects without
					; authentication).
					$g_dlProxyUser = ''
					$g_dlProxyPassword = ''
					LogW('Proxy account cleared')
				Else
					$g_dlProxyUser = $user
					$g_dlProxyPassword = $pass
					LogW('Proxy account set: ' & $user)
				EndIf
				_DlUpdateAuthButton()
				; Persist immediately so the account survives even if the
				; window is closed without clicking Start.
				SaveSettings()
				ExitLoop

			Case $btnCancel, $GUI_EVENT_CLOSE
				ExitLoop
		EndSwitch
	WEnd

	GUIDelete($form)
	GUICtrlSetState($g_dlForm, $GUI_ENABLE)
	WinActivate($g_dlForm)
EndFunc

; Enable or disable the proxy/accelerator controls (locked while downloading).
; When unlocking, each input is enabled only if its checkbox is ticked.
Func _DlLockSettings($lock)
	Local $st = $lock ? $GUI_DISABLE : $GUI_ENABLE
	GUICtrlSetState($g_dlChkProxy, $st)
	GUICtrlSetState($g_dlEdtProxy, $lock ? $GUI_DISABLE : ($g_dlProxyEnabled = 'yes' ? $GUI_ENABLE : $GUI_DISABLE))
	GUICtrlSetState($g_dlAuthButton, $lock ? $GUI_DISABLE : ($g_dlProxyEnabled = 'yes' ? $GUI_ENABLE : $GUI_DISABLE))
	GUICtrlSetState($g_dlChkAccel, $st)
	GUICtrlSetState($g_dlCboAccel, $lock ? $GUI_DISABLE : ($g_dlAccelEnabled = 'yes' ? $GUI_ENABLE : $GUI_DISABLE))
	GUICtrlSetState($g_dlChkAccelCustom, $st)
	GUICtrlSetState($g_dlEdtAccelCustom, $lock ? $GUI_DISABLE : ($g_dlAccelCustomEnabled = 'yes' ? $GUI_ENABLE : $GUI_DISABLE))
	GUICtrlSetState($g_dlEdtSegments, $st)
	GUICtrlSetState($g_dlEdtUrl, $lock ? $GUI_DISABLE : $GUI_ENABLE)
	GUICtrlSetState($g_dlEdtFileName, $lock ? $GUI_DISABLE : $GUI_ENABLE)
	GUICtrlSetState($g_dlEdtPath, $lock ? $GUI_DISABLE : $GUI_ENABLE)
	GUICtrlSetState($g_dlBrowseButton, $lock ? $GUI_DISABLE : $GUI_ENABLE)
EndFunc

; Folder picker for the download storage path: the dialog starts in the
; folder currently shown in the path field (the exe folder when it is empty);
; the chosen folder is filled into the field. Cancel keeps the field unchanged.
Func _DlBrowseFolder()
	Local $current = StringStripWS(GUICtrlRead($g_dlEdtPath), 3)
	Local $start = ResolveDir($current)
	Local $sel = FileSelectFolder($g_tPathLabel, '', 0, $start)
	If $sel = '' Then Return
	; FileSelectFolder returns the folder with a trailing backslash; strip it
	; so the field matches the style of a typed path.
	$sel = StringRegExpReplace($sel, '\\+$', '')
	GUICtrlSetData($g_dlEdtPath, $sel)
	LogW('Download folder selected: ' & $sel)
	; Persist the selection right away (same as the Start button does): the
	; global is synced to the resolved folder first, then all settings are
	; written from the current UI state.
	$g_downloadPath = ResolveDir($sel)
	_DlReadNetSettings()
EndFunc

; Open the download folder in Explorer. Usable at any time, including while
; a download is running: the message pumps during a transfer (DownloadProgress,
; the retry wait and the probe hook) route the button click here as well.
Func _DlOpenFolder()
	Local $dir = ResolveDir(StringStripWS(GUICtrlRead($g_dlEdtPath), 3))
	If FolderExists($dir) Then ShellExecute($dir)
EndFunc

; Open the file of the last completed download with its default application.
; The button is only visible after a completion, so the file normally exists;
; a missing file (moved/deleted meanwhile) is reported instead of failing
; silently.
Func _DlOpenFile()
	If $g_dlLastFile = '' Then Return
	If Not FileExists($g_dlLastFile) Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('The downloaded file no longer exists:', '下载的文件已不存在：') & @CRLF & $g_dlLastFile)
		_DlHideOpenFile()
		Return
	EndIf
	LogW('Opening downloaded file: ' & $g_dlLastFile)
	ShellExecute($g_dlLastFile)
EndFunc

; Hide (and disable) the "Open file" button and forget the last file. Called
; when a new download starts, when a new URL is typed or dropped, and when
; the last file turns out to be missing.
Func _DlHideOpenFile()
	$g_dlLastFile = ''
	GUICtrlSetState($g_dlOpenFileButton, $GUI_HIDE)
	GUICtrlSetState($g_dlOpenFileButton, $GUI_DISABLE)
EndFunc

; Refresh the file name input and the size label from the current URL: the
; derived file name overwrites the input, and the size label shows the probed
; size when the probe belongs to this URL ($g_dlProbedUrl). A server-provided
; name (Content-Disposition of the probe for this URL) is preferred over the
; URL-derived one, but only while the user has not edited the field (a manual
; edit is never overwritten by an automatic update). Called when the URL field
; changes, when the live probe finishes (see _DlLiveProbe) and when the HEAD
; probe of the running download finishes (see _DlRunDownload).
Func _DlUpdateFileName()
	Local $url = StringStripWS(GUICtrlRead($g_dlEdtUrl), 3)
	Local $name = _DlFileNameFromUrl($url)
	; Prefer the server-provided name when the probe belongs to this URL and
	; the user has not edited the field.
	If Not $g_dlFileNameEdited And $url <> '' And $url = $g_dlProbedUrl And $g_dlProbedFilename <> '' Then $name = $g_dlProbedFilename
	_DlSetFileName($name)
	Local $sizeText = ''
	If $url <> '' And $url = $g_dlProbedUrl And $g_dlProbedSize > 0 Then $sizeText = FormatFileSize($g_dlProbedSize)
	GUICtrlSetData($g_dlFileSizeValue, $sizeText)
EndFunc

; Write $name into the file name input and remember it as the last value the
; program set, so the message loop can tell a user edit apart from its own
; writes (and so a later automatic update knows the field is still "ours").
Func _DlSetFileName($name)
	$g_dlFileNameLastSet = $name
	GUICtrlSetData($g_dlEdtFileName, $name)
EndFunc

; Save the download progress on exit (called when the window is closed while
; idle/paused, so a later run can resume). For segmented downloads the
; progress file is already kept by the transfer loop; this only ensures the
; state is consistent.
Func _DlSaveProgressOnExit()
	; The segmented transfer loop saves the progress file every 5 seconds and
	; on pause/failure. Nothing extra to do here; the partial file and the
	; progress file survive the exit.
	LogW('Download window closed; partial download kept for a later resume')
EndFunc

; ---------------------------------------------------------------------------
; Download execution
; ---------------------------------------------------------------------------

; Validate the inputs, resolve the target file and run the download. Called
; when the user clicks Start (idle or paused). The window stays open; the
; state machine globals ($g_dlState) track the phase.
Func _DlStartDownload()
	Local $url = StringStripWS(GUICtrlRead($g_dlEdtUrl), 3)
	Local $dir = StringStripWS(GUICtrlRead($g_dlEdtPath), 3)
	Local $name = ''
	Local $remoteSize = 0
	Local $useSegmented = False
	Local $segResume = False
	Local $downloadError = 0
	Local $maxAttempts = 0
	Local $attempt = 0
	Local $dlResult = ''

	; -- Validate ---------------------------------------------------------------
	If $url = '' Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('Please enter the download URL.', '请填写下载地址。'))
		Return
	EndIf
	If Not StringRegExp($url, '(?i)^https?://') Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('The download URL must start with http:// or https://', '下载地址必须以 http:// 或 https:// 开头'))
		Return
	EndIf
	If $dir = '' Then $dir = '@ScriptDir'
	If GUICtrlRead($g_dlChkProxy) = $GUI_CHECKED And StringStripWS(GUICtrlRead($g_dlEdtProxy), 3) = '' Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('Please enter the download proxy address, e.g. http://127.0.0.1:7890 or socks5://127.0.0.1:1080.', '请填写下载代理地址，例如 http://127.0.0.1:7890 或 socks5://127.0.0.1:1080。'))
		Return
	EndIf
	If GUICtrlRead($g_dlChkAccelCustom) = $GUI_CHECKED And StringStripWS(GUICtrlRead($g_dlEdtAccelCustom), 3) = '' Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('Please enter the custom accelerator address, e.g. https://gh.example.com/', '请填写自定义加速代理地址，例如 https://gh.example.com/'))
		Return
	EndIf

	; The download folder must exist (or be creatable) and be writable.
	Local $fullDir = ResolveDir($dir)
	If Not FolderExists($fullDir) Then
		If Not DirCreate($fullDir) Then
			MsgBox($MB_ICONWARNING, 'GDownloader', T('Could not create the download folder:', '无法创建下载文件夹：') & @CRLF & $fullDir)
			Return
		EndIf
		LogW('Created download folder: ' & $fullDir)
	EndIf
	If Not IsDirWritable($fullDir) Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('The download folder is not writable:', '下载文件夹不可写：') & @CRLF & $fullDir)
		Return
	EndIf

	; File name: the (editable) file name input, pre-filled from the URL.
	; Invalid characters are rejected; an empty field asks the user to fill
	; it in (the URL may carry no usable name, e.g. a .../download link).
	$name = StringStripWS(GUICtrlRead($g_dlEdtFileName), 3)
	If $name = '' Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('Please enter the file name to save the download as.', '请填写保存的文件名。'))
		Return
	EndIf
	If StringRegExp($name, '[\\/:*?"<>|]') Then
		MsgBox($MB_ICONWARNING, 'GDownloader', T('The file name contains invalid characters: \ / : * ? " < > |', '文件名包含非法字符：\ / : * ? " < > |'))
		Return
	EndIf
	$g_downloadFile = $fullDir & $name
	; Remember the folder actually used (resolved), so the next run shows it
	; in the input field instead of the '@ScriptDir' placeholder.
	$g_downloadPath = $fullDir

	; Read and persist the proxy/accelerator combination from the UI.
	_DlReadNetSettings()
	; A new download starts: the "Open file" button (from the previous
	; completed download) is hidden until this one completes.
	_DlHideOpenFile()
	; Cancel any pending live size probe: the download runs its own probe
	; right below (with the full timeout), so the live one is redundant.
	$g_dlProbePendingUrl = ''
	; Reset the size probe for this URL: the probed size is appended to the
	; progress text when the HEAD probe of _DlRunDownload finishes. Only the
	; size label is cleared here; the file name input keeps whatever the user
	; typed (it is the source of truth for this download).
	$g_dlProbedUrl = $url
	$g_dlProbedSize = 0
	GUICtrlSetData($g_dlFileSizeValue, '')
	; Lock the settings while running.
	_DlLockSettings(True)
	$g_dlState = 'running'
	$g_dlPauseRequested = False
	$g_dlCloseRequested = False
	GUICtrlSetData($g_dlStartButton, $g_tPauseButton)
	; Show the progress value/bar while the download runs. It starts with the
	; "probing file size" text: the HEAD probe of _DlRunDownload runs before
	; the transfer, and the first progress callback replaces the text with
	; the live percentage/speed/size. The "Progress:" label is always visible.
	GUICtrlSetState($g_dlCompleteValue, $GUI_SHOW)
	GUICtrlSetState($g_dlProgress, $GUI_SHOW)
	GUICtrlSetData($g_dlCompleteValue, $g_tProbingLabel)
	GUICtrlSetData($g_dlProgress, 0)

	; Run the download (probe + retry loop with pause support).
	$dlResult = _DlRunDownload($url, $remoteSize, $useSegmented, $segResume, $downloadError, $maxAttempts, $attempt)

	If $dlResult = 'paused' Then
		If $g_dlCloseRequested Then
			; The window was closed during the transfer: the progress is
			; already saved; exit now.
			_DlSaveProgressOnExit()
			GUIDelete($g_dlForm)
			$g_dlForm = 0
			_ClearLinkRegistry()
			okExit()
		EndIf
		; User clicked Pause: go back to the paused state, keep the partial
		; file + progress. The current percentage stays visible.
		$g_dlState = 'paused'
		_DlLockSettings(False)
		GUICtrlSetData($g_dlStartButton, $g_tStartButton)
		Return
	EndIf

	If $dlResult = 'failed' Then
		; Download failed after all attempts. Keep the window alive and show
		; the error with a "Back" button: the user returns to the main window
		; (settings are still locked from the failed run) and can fix the
		; inputs and click Start again.
		If $useSegmented Then
			LogW('Keeping the partial file for a later resume: ' & $g_downloadFile)
		Else
			If FileExists($g_downloadFile) Then
				FileSetAttrib($g_downloadFile, '-R')
				FileDelete($g_downloadFile)
			EndIf
		EndIf
		ShowLinkMessage('GDownloader', T('Could not download the file:', '无法下载文件：') & @CRLF & $url & @CRLF & @CRLF & T('Error code: ', '错误代码：') & $downloadError & @CRLF & T('Attempts: ', '尝试次数：') & $maxAttempts, True)
		; Back to the main window: unlock the settings so the proxy/URL can
		; be corrected, and return to the idle state (Start begins a new run).
		_DlLockSettings(False)
		GUICtrlSetData($g_dlStartButton, $g_tStartButton)
		$g_dlState = 'idle'
		Return
	EndIf

	; 'done': download complete. The progress area shows only "Download
	; complete" (no percentage/speed, no file path hint); the window returns
	; to the editable idle state so the next download can start right away
	; (the URL stays in the field, the settings are unlocked and the button
	; reads "Start" again).
	; "Download complete  ·  100.0 MB": the size part is only shown when the
	; probe learned the total ($g_dlProbedSize).
	Local $doneText = $g_tDownloadCompleteLabel
	If $g_dlProbedSize > 0 Then $doneText &= '  ·  ' & FormatFileSize($g_dlProbedSize)
	GUICtrlSetData($g_dlCompleteValue, $doneText)
	GUICtrlSetState($g_dlCompleteValue, $GUI_SHOW)
	GUICtrlSetState($g_dlProgress, $GUI_HIDE)
	GUICtrlSetData($g_dlStartButton, $g_tStartButton)
	_DlLockSettings(False)
	$g_dlState = 'idle'
	; The download just completed: offer to open the file right away.
	$g_dlLastFile = $g_downloadFile
	GUICtrlSetState($g_dlOpenFileButton, $GUI_ENABLE)
	GUICtrlSetState($g_dlOpenFileButton, $GUI_SHOW)
	LogW('Download complete: ' & $g_downloadFile)
EndFunc

; Run the download: Range probe + retry loop with pause support.
; ByRef outputs: $remoteSize (updated when the HEAD probe learns the size),
; $useSegmented, $segResume, $downloadError, $maxAttempts, $attemptCount.
; Returns 'done' (complete), 'paused' (user paused or closed the window) or
; 'failed' (all attempts exhausted).
Func _DlRunDownload($url, ByRef $remoteSize, ByRef $useSegmented, ByRef $segResume, ByRef $downloadError, ByRef $maxAttempts, ByRef $attemptCount)
	Local $rangeOk = False
	Local $success = False
	Local $attempt = 0
	Local $msg = 0

	$useSegmented = False
	$segResume = False
	$downloadError = 0
	$maxAttempts = $g_downloadRetries + 1
	$attemptCount = 0

	; -- Size / Range probe -----------------------------------------------------
	; Probe the server once before the retry loop: the HEAD response provides
	; the Content-Length (shown in the window and used for the size check) and
	; the Range support (segmented download). The probe runs for every
	; download, not only for segmented ones, so the file size is always shown
	; when the server reports it.
	; With acceleration enabled the probe goes through the first accelerator
	; (falling back to the direct URL), so the check matches the URL that will
	; actually be downloaded.
	$g_netAbort = False
	$g_netPause = False
	$g_pumpGuiHook = '_ProbePumpHook'
	$rangeOk = _AccelHeadRequest($url)
	$g_pumpGuiHook = ''
	; The probe can be stopped by the Pause button or by closing the
	; window (see _ProbePumpHook); both set $g_dlPauseRequested.
	If $g_dlPauseRequested Or $g_netPause Then Return 'paused'
	If Not @error Then
		If $g_netHeadSize > 0 Then
			$remoteSize = $g_netHeadSize
			$g_dlProbedSize = $g_netHeadSize
			; Keep the probe state consistent with the live probe: the
			; Content-Disposition filename (if any) belongs to this URL.
			; _DlUpdateFileName only applies it when the user has not edited
			; the field, so an in-progress download is never renamed behind
			; the user's back.
			$g_dlProbedFilename = $g_netHeadFilename
			_DlUpdateFileName()
			LogW('File size from HEAD request: ' & $remoteSize & ' bytes')
		Else
			LogW('HEAD request returned no Content-Length; file size unknown')
		EndIf
		If $g_downloadSegments <= 1 Then
			LogW('Segmented download disabled, using single connection')
		ElseIf Not $rangeOk Then
			LogW('Server does not support Range requests, using single connection')
		ElseIf $remoteSize > $g_segmentThreshold Then
			$useSegmented = True
			LogW('Using segmented download (' & $g_downloadSegments & ' segments)')
		EndIf
	Else
		LogW('[WARN] HEAD probe failed (error=' & @error & '); file size unknown, downloading anyway')
	EndIf

	; -- Cross-process resume check ---------------------------------------------
	; Main() already scanned the download folder for an interrupted download
	; (via _NetSegProgressFind) and loaded its per-segment progress into
	; $g_netSegProgress. If that data is present and matches this download,
	; continue from it instead of starting over.
	If $useSegmented And $remoteSize > 0 Then
		If FileExists($g_downloadFile) And FileGetSize($g_downloadFile) = $remoteSize Then
			If IsArray($g_netSegProgress) And UBound($g_netSegProgress) = $g_downloadSegments Then
				$segResume = True
				LogW('Resuming a download interrupted by a previous run')
			EndIf
		EndIf
	EndIf

	; Notify the user if there's a partial download but it cannot be resumed.
	If Not $segResume And FileExists($g_downloadFile) And FileGetSize($g_downloadFile) > 0 Then
		MsgBox($MB_ICONINFORMATION, 'GDownloader', T('The previous download cannot be resumed. The download will start from the beginning.', '之前的下载无法断点续传，将从头开始下载。'))
	EndIf

	; -- Retry loop --------------------------------------------------------------
	For $attempt = 1 To $maxAttempts
		$attemptCount = $attempt
		If $attempt > 1 Then
			LogW('Retrying download (' & $attempt & '/' & $maxAttempts & ')')
			GUICtrlSetData($g_dlCompleteValue, '')
			; Interruptible wait: pump GUI messages so Pause works during the
			; retry pause (a plain Sleep would ignore clicks for 2 seconds).
			Local $waitEnd = TimerInit()
			While TimerDiff($waitEnd) < 2000
				$msg = GUIGetMsg()
				_HandleLinkClick($msg)
				If $msg = $g_dlOpenFolderButton Then _DlOpenFolder()
				If $msg = $g_dlStartButton And $g_dlState = 'running' Then
					; Pause clicked during the retry wait.
					$g_dlPauseRequested = True
					$g_netPause = True
				EndIf
				If $g_dlPauseRequested Then ExitLoop
				Sleep(100)
			WEnd
			If $g_dlPauseRequested Then Return 'paused'
		EndIf

		; Only delete the partial file when not resuming from it.
		If Not $segResume Then
			If FileExists($g_downloadFile) Then
				FileSetAttrib($g_downloadFile, '-R')
				FileDelete($g_downloadFile)
			EndIf
		EndIf

		; Reset the speed tracker, but keep the last percent when resuming
		; so the display doesn't briefly show 0% before updating.
		ResetDownloadSpeed()
		If Not $segResume Then $g_downloadLastPercent = -1
		$g_downloadCanceled = False
		$g_netPause = False
		$downloadError = 0

		If $useSegmented Then
			$success = _AccelTryDownload($url, $g_downloadFile, $remoteSize, $g_downloadSegments, $segResume, 'DownloadProgress')
		Else
			$success = _AccelTryDownload($url, $g_downloadFile, $remoteSize, 1, $segResume, 'DownloadProgress')
		EndIf
		$downloadError = @error

		; Paused by the user (Pause button or window close during transfer).
		If $g_dlPauseRequested Or $downloadError = 11 Then
			LogW('Download paused by user')
			Return 'paused'
		EndIf

		If $success And FileExists($g_downloadFile) And FileGetSize($g_downloadFile) > 0 Then
			; Verify the downloaded size matches the probed size.
			If $remoteSize > 0 Then
				Local $actualSize = FileGetSize($g_downloadFile)
				If $actualSize <> $remoteSize Then
					LogW('[ERROR] Size mismatch: expected ' & $remoteSize & ', got ' & $actualSize)
					$success = False
					$downloadError = -3
				EndIf
			EndIf
			If $success Then Return 'done'
		EndIf

		$success = False
		If $downloadError = 0 Then $downloadError = -2
		LogW('[ERROR] Download attempt ' & $attempt & ' failed, error=' & $downloadError)

		; Decide whether the next attempt can resume from the partial file.
		$segResume = _AccelCanResume($g_downloadFile, $remoteSize, $g_downloadSegments)
		If $segResume Then LogW('Next attempt will resume from the partial file')
	Next

	Return 'failed'
EndFunc
