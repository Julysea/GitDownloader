#Region ;**** Directives created by AutoIt3Wrapper_GUI ****
#AutoIt3Wrapper_Outfile_x64=GDownloader.exe
#AutoIt3Wrapper_Res_Comment=Pure Downloader
#AutoIt3Wrapper_Res_Description=Downloads a file from a URL with acceleration proxies, segmented download and resume
#AutoIt3Wrapper_Res_Fileversion=1.0.0.0
#EndRegion ;**** Directives created by AutoIt3Wrapper_GUI ****

; ---------------------------------------------------------------------------
; GDownloader
;
; A pure downloader. It downloads one file from a
; URL into a fixed download folder and does nothing else: no repository
; checks, no extraction, no installation :
;   - download acceleration: the four built-in GitHub download accelerators
;     (drop-down selection) and a custom accelerator (independent options,
;     custom first, fallback to the direct URL);
;   - download network proxy (HTTP/SOCKS5, configured in the download
;     window, applied to every connection);
;   - segmented parallel download with a Range probe;
;   - resume: an interrupted download continues from its sidecar progress
;     file on the next run;
;   - retry on failure, live speed display, Pause/Continue.
;
; New here:
;   - the download URL is typed into the window or dropped onto it
;     (drag & drop URL recognition);
;   - the download folder is a fixed, configurable path (default: the
;     folder of GDownloader.exe); the file name is derived from the URL
;     and can be edited in the window before starting the download.
;
; Layout (this file is the entry point: Global state and Main()):
;   include\lang.au3       language detection and T() translation helper
;   include\log.au3        logging, error dialogs and exit helpers
;   include\helpers.au3    path and URL helpers
;   include\config.au3     gdownloader.ini load/save
;   include\net.au3        libcurl GET/download, segmented download, resume,
;                          download network proxy
;   include\accel.au3      accelerated download links (built-in GitHub
;                          download accelerators, custom accelerator)
;   include\download.au3   download window, drag & drop and download execution
;
; All modules are included once; functions are global in AutoIt, so the
; include order only matters for top-level code (there is none in the modules).
; ---------------------------------------------------------------------------

#include <File.au3>
#include <ButtonConstants.au3>
#include <GUIConstantsEx.au3>
#include <EditConstants.au3>
#include <StaticConstants.au3>
#include <WindowsConstants.au3>
#include <ComboConstants.au3>
#include <MsgBoxConstants.au3>
#include <StringConstants.au3>

; Project modules
#include "include\lang.au3"
#include "include\log.au3"
#include "include\helpers.au3"
#include "include\config.au3"
#include "include\net.au3"
#include "include\accel.au3"
#include "include\download.au3"

Global $g_workingDir = @ScriptDir & '\'
Global $g_iniFile = $g_workingDir & 'gdownloader.ini'

; Window geometry (single window).
Global Const $g_winW = 560
Global Const $g_winH = 450

; Shared width of every button in the window (browse / open file / open
; folder / start-pause). Short labels are padded with spaces in lang.au3 so
; that they fill the button (see SetLanguage).
Global Const $g_btnW = 120

; UI font (one size up from the AutoIt default 9pt; Microsoft YaHei keeps
; Chinese and Latin glyphs at the same visual size, so the input fields match
; the Chinese labels).
Global Const $g_fontName = 'Microsoft YaHei'
Global Const $g_fontSize = 10

; Settings (defaults are used on the first run and then written to the ini)
; The download URL is not a setting: it is never persisted and the URL field
; always starts empty.
Global $g_downloadPath = ''           ; empty = the folder of GDownloader.exe
Global $g_logFile = 'gdownloader.log'
Global $g_userAgent = 'GDownloader/1.0'
Global $g_downloadRetries = 2
Global $g_downloadSegments = 4
Global $g_segmentThreshold = 10485760

; Download network proxy (download window). The download needs both
; connectivity and speed; the proxy is chosen in the download window and
; applied to every connection (HEAD probe, single and segmented downloads).
; Default: off (direct connection).
Global $g_dlProxyEnabled = 'no'
Global $g_dlProxyServer = ''
Global $g_dlProxyUser = ''          ; proxy account (empty = no authentication)
Global $g_dlProxyPassword = ''      ; proxy password (stored in plain text in the ini, by design)

; Accelerated download links (built-in GitHub download accelerators).
; The four built-in accelerators are fixed (see accel.au3); the window picks
; one of them with a drop-down, and the custom one is configurable.
; Default: acceleration off.
Global $g_dlAccelEnabled = 'no'
Global $g_dlAccelSelected = 'https://gh-proxy.org/'
Global $g_dlAccelCustomEnabled = 'no'
Global $g_dlAccelCustom = ''

; Runtime state
Global $g_lang = 'en'
Global $g_langOverride = ''      ; 'en' / 'zh' from --lang=..., '' = auto-detect
Global $g_downloadFile = ''
Global $g_downloadLastPercent = -1
Global $g_downloadCanceled = False
Global $g_downloadSpeedTimer = 0        ; TimerInit() of the last speed sample
Global $g_downloadSpeedBytes = 0        ; Bytes received at the last speed sample
Global $g_downloadSpeed = 0             ; Smoothed speed in bytes/s, 0 = unknown
Global $g_downloadLastSpeedText = ''    ; Last speed text shown in the window

; Download window state (the window carries the accelerator configuration
; and the Start/Pause control).
Global $g_dlForm = 0
Global $g_dlState = 'idle'              ; 'idle' | 'running' | 'paused'
Global $g_dlPauseRequested = False      ; set by Pause / window close
Global $g_dlCloseRequested = False      ; set when the window is closed during a transfer
Global $g_dlStartButton = 0
Global $g_dlOpenFolderButton = 0
Global $g_dlOpenFileButton = 0
Global $g_dlChkProxy = 0
Global $g_dlEdtProxy = 0
Global $g_dlAuthButton = 0          ; proxy account button (next to the proxy input)
Global $g_dlChkAccel = 0
Global $g_dlCboAccel = 0
Global $g_dlChkAccelCustom = 0
Global $g_dlEdtAccelCustom = 0
Global $g_dlEdtSegments = 0         ; download thread count input (segmented downloads)
Global $g_dlEdtUrl = 0
Global $g_dlEdtFileName = 0       ; editable file name (derived from the URL, user may override)
Global $g_dlFileNameLastSet = ''  ; last value the program wrote into the file name input (edit detection)
Global $g_dlFileNameEdited = False ; True when the user edited the file name input since the last URL change
Global $g_dlFileSizeValue = 0     ; probed file size (file size row)
Global $g_dlEdtPath = 0
Global $g_dlBrowseButton = 0
Global $g_dlCompleteValue = 0
Global $g_dlProgress = 0
Global $g_dlProgressLabel = 0         ; "Progress:" label (hidden until a download runs)
Global $g_dlLastFile = ''            ; file of the last completed download
Global $g_dlLastUrlText = ''         ; URL field text at the last check (change detection)

; File size probe state (HEAD request before every download).
Global $g_dlProbedSize = 0           ; Content-Length of the current download (0 = unknown)
Global $g_dlProbedUrl = ''           ; URL the probe belongs to (change detection)
Global $g_dlProbedFilename = ''      ; filename from the probe's Content-Disposition ('' = none)

; Live size probe state (HEAD request while the user types the URL, so the
; size shows up next to the file name input before the download starts).
Global $g_dlProbePendingUrl = ''     ; URL waiting to be probed ('' = none)
Global $g_dlProbeTimer = 0           ; TimerInit() of the last URL change (debounce)
Global $g_dlProbeAborted = False     ; window closed during the live probe

; Translations (filled by SetLanguage)
Global $g_tCloseButton = '&Close'
Global $g_tBackButton = '&Back'
Global $g_tOpenFolderButton = '&Open folder'
Global $g_tOpenFileButton = '&Open file'
Global $g_tBrowseButton = '&Browse...'
Global $g_tFormTitle = 'GDownloader'
Global $g_tUrlLabel = 'Download URL:'
Global $g_tPathLabel = 'Download storage folder:'
Global $g_tProxyLabel = 'Proxy'
Global $g_tAuthButton = 'User auth'
Global $g_tAuthButtonSet = 'Account set'
Global $g_tAccelLabel = 'Accelerator'
Global $g_tAccelCustomLabel = 'Custom accelerator'
Global $g_tSegmentsLabel = 'Download threads'
Global $g_tAccelSiteTip = ''
Global $g_tColon = ': '
Global $g_tStartButton = '&Start'
Global $g_tPauseButton = '&Pause'
Global $g_tStatusCompleteLabel = 'Progress'
Global $g_tFileNameLabel = 'File name:'
Global $g_tFileNameTip = ''
Global $g_tFileSizeLabel = 'File size:'
Global $g_tProbingLabel = 'Probing file size...'
Global $g_tDetecting = 'Detecting...'
Global $g_tDownloadCompleteLabel = 'Download complete'
Global $g_tDropNotUrl = ''
Global $g_tDropUrlFilled = ''

Main()
Exit

Func Main()
	LogW('******** GDownloader starting ********')

	; --lang=en / --lang=zh forces the UI language (useful for testing the
	; other language on a system whose display language differs).
	Local $aLang = StringRegExp($CmdLineRaw, '(?i)--lang=(en|zh)', 1)
	If IsArray($aLang) Then $g_langOverride = StringLower($aLang[0])

	If FileExists($g_iniFile) Then
		LoadSettings()
	Else
		; First run: initialize the download folder to the folder of
		; GDownloader.exe and create the config file with the default
		; values (the window shows the initialized path).
		$g_downloadPath = $g_workingDir
		SaveSettings()
	EndIf
	SetLanguage()

	; A previous run may have left an interrupted download. If the target
	; file and its sidecar progress file are both intact, the per-segment
	; progress is loaded into $g_netSegProgress so the download can be
	; resumed when the user clicks Start (the window still opens in the
	; clean idle state; the URL is not restored).
	Local $downloadDir = ResolveDir($g_downloadPath)
	Local $resumeFile = _NetSegProgressFind($downloadDir)
	If $resumeFile <> '' Then
		LogW('Interrupted download found in the download folder: ' & $resumeFile)
		LogW('Its URL: ' & $g_netSegResumeUrl)
	EndIf

	; The window runs its own message loop and exits the program directly
	; (okExit) on every close path; it never returns.
	ShowDownloadWindow()
EndFunc