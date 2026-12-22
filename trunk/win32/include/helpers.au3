#include-once
; ---------------------------------------------------------------------------
; Path and URL helpers
; ---------------------------------------------------------------------------
#include <File.au3>

Func ResolveFile($path)
	If $path = '' Then Return ''
	$path = StringReplace($path, '@ScriptDir', $g_workingDir)
	Return _PathFull($path, $g_workingDir)
EndFunc

Func ResolveDir($path)
	Local $full = ''
	If $path = '' Then Return $g_workingDir
	$path = StringReplace($path, '@ScriptDir', $g_workingDir)
	$full = _PathFull($path, $g_workingDir)
	If StringRight($full, 1) <> '\' Then $full &= '\'
	Return $full
EndFunc

Func FolderExists($path)
	If Not FileExists($path) Then Return False
	Return StringInStr(FileGetAttrib($path), 'D') > 0
EndFunc

Func IsDirWritable($dir)
	Local $test = $dir & '.gitdownloader_write_test.tmp'
	Local $h = FileOpen($test, 2)
	If $h = -1 Then Return False
	FileClose($h)
	FileDelete($test)
	Return True
EndFunc

; Host part of a URL, lowercase, without scheme and path.
Func UrlHost($url)
	Local $m = StringRegExp($url, '(?i)^https?://([^/?#]+)', 1)
	If @error Then Return ''
	Return StringLower($m[0])
EndFunc

; True for github.com and its subdomains (api.github.com, ...).
Func IsGithubHost($host)
	Local $h = StringLower($host)
	Return $h = 'github.com' Or StringRight($h, 11) = '.github.com'
EndFunc