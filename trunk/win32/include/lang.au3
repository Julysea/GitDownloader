#include-once
; ---------------------------------------------------------------------------
; Language detection and translation helper
; ---------------------------------------------------------------------------
Func SetLanguage()
	Local $lang = @MUILang
	If $lang = '' Then $lang = @OSLang

	$g_lang = 'en'
	If StringInStr('|0804|1004|0404|0C04|1404|', '|' & $lang & '|') Then $g_lang = 'zh'
	; Command-line override (--lang=en / --lang=zh) wins over auto-detection.
	If $g_langOverride = 'en' Or $g_langOverride = 'zh' Then $g_lang = $g_langOverride

	$g_tCloseButton = T('&Close', '关闭(&C)')
	$g_tBackButton = T('&Back', '返回(&B)')
	$g_tOpenFolderButton = T('&Open folder', '打开文件夹(&O)')
	$g_tOpenFileButton = T('&Open file', '打开文件(&F)')
	; Short button labels get spaces between the characters so that all the
	; buttons have a similar visual width (the buttons share one fixed width;
	; see ShowDownloadWindow).
	$g_tBrowseButton = T('&Browse...', '浏     览  (&B)...')
	$g_tStartButton = T('&Start', '开     始  (&S)')
	$g_tPauseButton = T('&Pause', '暂     停  (&P)')
	$g_tFormTitle = T('GDownloader', 'GDownloader')
	$g_tUrlLabel = T('Download URL:', '下载地址：')
	$g_tPathLabel = T('Storage folder:', '存储路径：')
	$g_tProxyLabel = T('Proxy', '网络代理')
	$g_tAuthButton = T('User auth (&U)', '用户验证 (&U)')
	$g_tAuthButtonSet = T('Account set (&U)', '已设账号 (&U)')
	$g_tAccelLabel = T('Accelerator', '加速代理')
	$g_tAccelCustomLabel = T('Custom accelerator', '自定义加速代理')
	$g_tSegmentsLabel = T('Download threads', '下载线程数')
	$g_tAccelSiteTip = T('Accelerator service website', '加速代理服务网站')
	$g_tColon = T(': ', '：')
	$g_tStatusCompleteLabel = T('Progress', '进度')
	$g_tFileNameLabel = T('File name:', '文件名称：')
	$g_tFileNameTip = T('The file name to save the download as. Pre-filled from the download URL; edit it freely.', '保存下载文件使用的文件名。默认从下载地址推导，可自由修改。')
	$g_tFileSizeLabel = T('File size:', '文件大小：')
	$g_tProbingLabel = T('Probing file size...', '正在探测文件大小...')
	$g_tDetecting = T('Detecting...', '检测识别中……')
	$g_tDownloadCompleteLabel = T('Download complete', '下载完成')
	$g_tDropNotUrl = T('The dropped item is not a download URL (http/https). Only download URLs are supported.', '拖入的内容不是下载地址（http/https）。本程序只支持下载地址。')
	$g_tDropUrlFilled = T('Download URL recognized and filled in.', '已识别下载地址并填入。')
EndFunc

Func T($en, $zh)
	If $g_lang = 'zh' Then Return $zh
	Return $en
EndFunc