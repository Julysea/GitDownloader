#include-once
; ---------------------------------------------------------------------------
; Accelerated download links (GitHub download accelerators)
;
; When enabled in the window, GitHub download URLs are prefixed with an
; accelerator address, e.g.
;   https://gh-proxy.org/https://github.com/owner/repo/releases/download/v1/file.zip
; The accelerator list is user-editable (the "Edit" button next to the
; drop-down opens the edit dialog); the window picks one of the addresses
; with a drop-down. The download falls back to the direct URL when the
; accelerator fails. An empty list means no acceleration.
;
; The initial list holds the four accelerators from https://gh-proxy.com/;
; deleting gdownloader.ini restores it on the next run.
; ---------------------------------------------------------------------------

; The accelerator list (user-editable). The initial four addresses come from
; https://gh-proxy.com/; the edit dialog replaces the whole list and the
; result is persisted in the ini (DownloadAccelList). An empty list is
; allowed: it simply means no acceleration.
Global $g_accelList[4] = ['https://gh-proxy.org/', 'https://v4.gh-proxy.org/', 'https://v6.gh-proxy.org/', 'https://cdn.gh-proxy.org/']

; True when $addr is in the accelerator list.
Func _AccelIsKnown($addr)
	For $i = 0 To UBound($g_accelList) - 1
		If $g_accelList[$i] = $addr Then Return True
	Next
	Return False
EndFunc

; Join an array of accelerator addresses into the pipe-separated string
; GUICtrlSetData expects for a combo box.
Func _AccelJoinList($list)
	Local $s = ''
	For $i = 0 To UBound($list) - 1
		If $s <> '' Then $s &= '|'
		$s &= $list[$i]
	Next
	Return $s
EndFunc

; Normalize an accelerator address: trim, add a missing scheme, make sure it
; ends with a single '/'. Returns '' when the result is empty.
Func _AccelNormalize($p)
	Local $s = StringStripWS($p, 3)
	If $s = '' Then Return ''
	If Not StringRegExp($s, '(?i)^https?://') Then $s = 'https://' & $s
	$s = StringRegExpReplace($s, '/+$', '') & '/'
	Return $s
EndFunc

; True for github.com and its subdomains (the accelerators only proxy
; GitHub, so other hosts are downloaded directly).
Func _AccelIsGithubUrl($url)
	Local $host = UrlHost($url)
	Return IsGithubHost($host)
EndFunc

; Build the list of accelerators to try, in order. With acceleration ticked
; the list holds the accelerator selected in the drop-down (the first entry
; of $g_accelList when the selection is no longer in the list, e.g. after
; the list was edited); without acceleration (or with an empty list) the
; result is empty, which means a plain direct download.
Func _AccelBuildList()
	Local $list[0]
	If $g_dlAccelEnabled = 'yes' And UBound($g_accelList) > 0 Then
		Local $sel = $g_dlAccelSelected
		If Not _AccelIsKnown($sel) Then $sel = $g_accelList[0]
		ReDim $list[UBound($list) + 1]
		$list[UBound($list) - 1] = $sel
	EndIf
	Return $list
EndFunc

; Wrap $url with an accelerator prefix: "https://gh-proxy.org/" & $url.
Func _AccelWrapUrl($url, $prefix)
	Return $prefix & $url
EndFunc

; Download $url to $file, trying the accelerators in order and falling back
; to the direct URL. $url is the original (unwrapped) download URL.
; $size/$segments/$resume/$callback are passed to the download functions
; (see NetDownloadSegmented / NetDownload). Cancellation (error 9) and
; pause (error 11) stop immediately and are reported as-is; other failures
; move on to the next accelerator. Returns True/False with
; SetError(code, httpStatus) like the underlying download functions.
Func _AccelTryDownload($url, $file, $size, $segments, $resume, $callback)
	Local $list = 0
	Local $i = 0
	Local $ok = False
	Local $err = 0
	Local $status = 0
	Local $tryUrl = ''

	$list = _AccelBuildList()
	; Without acceleration (neither option ticked) or for non-GitHub URLs
	; this is a plain direct download.
	If UBound($list) = 0 Or Not _AccelIsGithubUrl($url) Then
		$ok = _AccelRunDownload($url, $file, $size, $segments, $resume, $callback)
		$err = @error
		$status = @extended
		Return SetError($err, $status, $ok)
	EndIf

	For $i = 0 To UBound($list) - 1
		$tryUrl = _AccelWrapUrl($url, $list[$i])
		LogW('Accelerated download attempt ' & ($i + 1) & '/' & UBound($list) & ': ' & $tryUrl)
		$ok = _AccelRunDownload($tryUrl, $file, $size, $segments, $resume, $callback)
		$err = @error
		$status = @extended
		If $ok Then Return SetError(0, $status, True)
		; Canceled or paused by the user: keep the partial file and stop.
		; Without this a pause would be treated as an accelerator failure
		; and the download would silently continue through the next channel.
		If $err = 9 Or $err = 11 Then Return SetError($err, $status, False)
		LogW('[WARN] Accelerator failed (' & $list[$i] & '), error=' & $err)
		; Carry the resume state to the next accelerator: a failed segmented
		; attempt keeps its per-segment progress in $g_netSegProgress, so the
		; next attempt continues from it instead of starting over. Without
		; this the download would restart from 0 on every channel switch.
		; (NetDownloadSegmented falls back to a fresh start on its own when
		; the file is missing or has the wrong size.)
		$resume = _AccelCanResume($file, $size, $segments)
	Next

	; Every accelerator failed: fall back to the direct URL.
	LogW('All accelerators failed, falling back to the direct URL: ' & $url)
	$ok = _AccelRunDownload($url, $file, $size, $segments, $resume, $callback)
	$err = @error
	$status = @extended
	Return SetError($err, $status, $ok)
EndFunc

; True when a failed attempt left resumable per-segment progress: the target
; file exists at the full (preallocated) size and $g_netSegProgress holds one
; value per segment. Used to carry the resume state across accelerator
; switches inside one _AccelTryDownload run.
Func _AccelCanResume($file, $size, $segments)
	If $size <= 0 Or $segments < 1 Then Return False
	If Not FileExists($file) Then Return False
	If FileGetSize($file) <> $size Then Return False
	If Not IsArray($g_netSegProgress) Then Return False
	If UBound($g_netSegProgress) <> $segments Then Return False
	Return True
EndFunc

; Run one download attempt (segmented or single) and return its result.
; The error code and HTTP status of the download call are preserved for the
; caller: reading @error after "Return $ok" would yield 0, because the
; return statement itself clears it.
Func _AccelRunDownload($url, $file, $size, $segments, $resume, $callback)
	Local $ok = False
	Local $err = 0
	Local $status = 0
	If $segments > 1 And $size > 0 Then
		$ok = NetDownloadSegmented($url, $file, $size, $segments, $callback, $resume)
	Else
		$ok = NetDownload($url, $file, $callback, $size)
	EndIf
	$err = @error
	$status = @extended
	Return SetError($err, $status, $ok)
EndFunc

; Probe Range support / Content-Length for $url through the first available
; accelerator, falling back to the direct URL. Sets $g_netHeadSize like
; _NetHeadRequest. Returns True when the probed URL supports Range requests.
Func _AccelHeadRequest($url, $timeout = 30)
	Local $list = 0
	Local $ok = False

	If _AccelIsGithubUrl($url) Then
		$list = _AccelBuildList()
		If UBound($list) > 0 Then
			$ok = _NetHeadRequest(_AccelWrapUrl($url, $list[0]), $timeout)
			If Not @error And $ok Then Return True
			LogW('[WARN] Accelerator HEAD probe failed (' & $list[0] & '), probing the direct URL')
		EndIf
	EndIf
	Return _NetHeadRequest($url, $timeout)
EndFunc