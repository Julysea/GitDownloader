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
	$g_tFormTitle = T('GitDownloader', 'GitDownloader')
	$g_tUrlLabel = T('Download URL:', '下载地址：')
	$g_tPathLabel = T('Download storage folder:', '下载存储路径：')
	$g_tProxyLabel = T('Download proxy', '下载网络代理')
	$g_tAccelLabel = T('Download accelerator', '下载加速代理')
	$g_tAccelCustomLabel = T('Custom download accelerator', '自定义下载加速代理')
	$g_tAccelSiteTip = T('Accelerator service website', '加速代理服务网站')
	$g_tColon = T(': ', '：')
	$g_tPausedLabel = T('Paused', '已暂停')
	$g_tPausingLabel = T('Pausing, please wait...', '正在暂停，请稍候...')
	$g_tStatusCompleteLabel = T('Progress', '进度')
	$g_tFileInfoLabel = T('File info:', '文件信息：')
	$g_tProbingLabel = T('Probing file size...', '正在探测文件大小...')
	$g_tDownloadCompleteLabel = T('Download complete', '下载完成')
	$g_tPausedHint = T('Paused. Click "Start" to continue from the breakpoint; the proxy combination can be changed.', '已暂停。点击"开始"从断点继续；可先更改代理组合。')
	$g_tDropNotUrl = T('The dropped item is not a download URL (http/https). Only download URLs are supported.', '拖入的内容不是下载地址（http/https）。本程序只支持下载地址。')
	$g_tDropUrlFilled = T('Download URL recognized and filled in.', '已识别下载地址并填入。')
	$g_tDropBusy = T('A download is running; new URLs are not accepted until it finishes or is paused.', '下载进行中，完成或暂停前不接受新的下载地址。')
EndFunc

Func T($en, $zh)
	If $g_lang = 'zh' Then Return $zh
	Return $en
EndFunc