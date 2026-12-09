param([switch]$Startup, [int]$CheckSize = 0, [switch]$SelfTest, [int]$ApplySize = 0)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$cursorKey = 'HKCU:\Control Panel\Cursors'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'CuteCursorStudio'
$backup = Join-Path $root '安装前鼠标设置.json'
$config = Join-Path $root '设置.json'
$roles = @('Arrow','Help','AppStarting','Wait','Crosshair','IBeam','NWPen','No','SizeNS','SizeWE','SizeNWSE','SizeNESW','SizeAll','UpArrow','Hand')
$hotspots = @{Arrow=@(3,3);Help=@(3,3);AppStarting=@(3,3);Wait=@(22,22);Crosshair=@(22,22);IBeam=@(20,24);NWPen=@(5,48);No=@(22,22);SizeNS=@(22,25);SizeWE=@(22,25);SizeNWSE=@(22,25);SizeNESW=@(22,25);SizeAll=@(22,25);UpArrow=@(22,3);Hand=@(4,6)}
$systemIds = @{Arrow=32512;IBeam=32513;Wait=32514;Crosshair=32515;UpArrow=32516;SizeNWSE=32642;SizeNESW=32643;SizeWE=32644;SizeNS=32645;SizeAll=32646;No=32648;Hand=32649;AppStarting=32650;Help=32651;NWPen=32631}
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.IO;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class GoldenCursorNative {
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] public static extern IntPtr LoadImage(IntPtr h, string name, uint type, int x, int y, uint flags);
    [DllImport("user32.dll", SetLastError=true)] public static extern bool DestroyCursor(IntPtr h);
    [DllImport("user32.dll", SetLastError=true)] public static extern bool SystemParametersInfo(uint action, uint param, IntPtr data, uint flags);
    [DllImport("user32.dll", SetLastError=true)] public static extern bool SetSystemCursor(IntPtr cursor, uint id);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr LoadCursor(IntPtr module, IntPtr id);
    [StructLayout(LayoutKind.Sequential)] public struct IconInfo { public bool icon; public uint x, y; public IntPtr mask, color; }
    [StructLayout(LayoutKind.Sequential)] public struct BitmapInfo { public int type, width, height, widthBytes; public ushort planes, bitsPixel; public IntPtr bits; }
    [DllImport("user32.dll", SetLastError=true)] public static extern bool GetIconInfo(IntPtr icon, out IconInfo info);
    [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern int GetObject(IntPtr obj, int size, out BitmapInfo bitmap);
    [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr obj);
    public static int SystemArrowWidth() {
        var h=LoadCursor(IntPtr.Zero,new IntPtr(32512)); IconInfo i;
        if (h==IntPtr.Zero || !GetIconInfo(h,out i)) throw new System.ComponentModel.Win32Exception();
        try { BitmapInfo b; if (GetObject(i.color != IntPtr.Zero ? i.color : i.mask, Marshal.SizeOf(typeof(BitmapInfo)), out b)==0) throw new System.ComponentModel.Win32Exception(); return b.width; }
        finally { if(i.color!=IntPtr.Zero) DeleteObject(i.color); if(i.mask!=IntPtr.Zero) DeleteObject(i.mask); }
    }
    public static void Make(string source, string destination, int size, int hx, int hy) {
        using (var input = new Bitmap(source))
        using (var image = new Bitmap(size, size, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(image)) {
                g.CompositingMode = CompositingMode.SourceCopy;
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(input, new Rectangle(0,0,size,size), 0,0,input.Width,input.Height,GraphicsUnit.Pixel);
            }
            int maskStride = ((size + 31) / 32) * 4;
            int pixelBytes = size * size * 4, maskBytes = maskStride * size;
            using (var file = new BinaryWriter(File.Open(destination, FileMode.Create))) {
                file.Write((ushort)0); file.Write((ushort)2); file.Write((ushort)1);
                file.Write((byte)(size == 256 ? 0 : size)); file.Write((byte)(size == 256 ? 0 : size)); file.Write((byte)0); file.Write((byte)0);
                file.Write((ushort)hx); file.Write((ushort)hy); file.Write(40 + pixelBytes + maskBytes); file.Write(22);
                file.Write(40); file.Write(size); file.Write(size * 2); file.Write((ushort)1); file.Write((ushort)32);
                file.Write(0); file.Write(pixelBytes); file.Write(0); file.Write(0); file.Write(0); file.Write(0);
                for (int y=size-1; y>=0; y--) for (int x=0; x<size; x++) { Color c=image.GetPixel(x,y); file.Write(c.B); file.Write(c.G); file.Write(c.R); file.Write(c.A); }
                for (int y=size-1; y>=0; y--) for (int b=0; b<maskStride; b++) {
                    byte bits=0; for (int bit=0; bit<8; bit++) { int x=b*8+bit; if (x<size && image.GetPixel(x,y).A==0) bits |= (byte)(128 >> bit); } file.Write(bits);
                }
            }
        }
    }
}
'@
function New-CursorFiles([int]$size) {
    if ($size -lt 32 -or $size -gt 256) { throw '指针大小必须在 32 到 256 之间。' }
    $dir = Join-Path $root ("已生成\$size")
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    foreach ($role in $roles) {
        $path = Join-Path $dir ($role + '.cur')
        if (-not (Test-Path -LiteralPath $path)) {
            $master = Join-Path $root ('素材\' + $role + '.png')
            if (-not (Test-Path -LiteralPath $master)) { throw "缺少素材：$master" }
            $h = $hotspots[$role]
            $hx = [Math]::Min($size-1, [int][Math]::Round($h[0] * $size / 64.0))
            $hy = [Math]::Min($size-1, [int][Math]::Round($h[1] * $size / 64.0))
            $tmp = $path + '.tmp'
            try { [GoldenCursorNative]::Make($master, $tmp, $size, $hx, $hy); Move-Item -LiteralPath $tmp -Destination $path -Force }
            finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
        }
        $handle = [GoldenCursorNative]::LoadImage([IntPtr]::Zero, $path, 2, 0, 0, 0x10)
        if ($handle -eq [IntPtr]::Zero) { throw "Windows 无法加载指针：$path" }
        [void][GoldenCursorNative]::DestroyCursor($handle)
    }
    return $dir
}
function Apply-Cursors([int]$size, [bool]$makeBackup) {
    $dir = New-CursorFiles $size
    if ($makeBackup -and -not (Test-Path -LiteralPath $backup)) {
        $old = Get-ItemProperty -Path $cursorKey
        $saved = [ordered]@{}
        foreach ($role in $roles) { $saved[$role] = [string]$old.$role }
        $saved | ConvertTo-Json | Set-Content -LiteralPath $backup -Encoding UTF8
    }
    foreach ($role in $roles) { Set-ItemProperty -Path $cursorKey -Name $role -Value (Join-Path $dir ($role + '.cur')) }
    if (-not [GoldenCursorNative]::SystemParametersInfo(0x57, 0, [IntPtr]::Zero, 2)) { throw '无法刷新系统指针，请注销并重新登录。' }
    foreach ($role in $roles) {
        $path = Join-Path $dir ($role + '.cur')
        $handle = [GoldenCursorNative]::LoadImage([IntPtr]::Zero, $path, 2, 0, 0, 0x10)
        if ($handle -eq [IntPtr]::Zero) { throw "无法加载指针：$path" }
        if (-not [GoldenCursorNative]::SetSystemCursor($handle, [uint32]$systemIds[$role])) {
            [void][GoldenCursorNative]::DestroyCursor($handle)
            throw "无法设置系统指针：$role"
        }
    }
    if ([GoldenCursorNative]::SystemArrowWidth() -ne $size) { throw '系统显示的指针尺寸与所选尺寸不一致。' }
}
function Set-Startup([bool]$enabled) {
    if ($enabled) {
        $scriptPath = Join-Path $root 'CursorStudio.ps1'
        $command = '"' + (Join-Path $PSHOME 'powershell.exe') + '" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $scriptPath + '" -Startup'
        Set-ItemProperty -Path $runKey -Name $runName -Value $command
    } else { Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue }
}
function Restore-Cursors {
    if (-not (Test-Path -LiteralPath $backup)) { throw '还没有安装前的鼠标备份；首次应用后会自动创建。' }
    $saved = Get-Content -LiteralPath $backup -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($role in $roles) { Set-ItemProperty -Path $cursorKey -Name $role -Value ([string]$saved.$role) }
    if (-not [GoldenCursorNative]::SystemParametersInfo(0x57, 0, [IntPtr]::Zero, 2)) { throw '无法刷新系统指针，请注销并重新登录。' }
    Set-Startup $false
}
if ($CheckSize) { $dir = New-CursorFiles $CheckSize; Write-Output "Validated: $dir"; exit 0 }
if ($SelfTest) {
    $old = Get-ItemProperty -Path $cursorKey
    $saved = @{}
    foreach ($role in $roles) { $saved[$role] = [string]$old.$role }
    $previousRun = Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
    try {
        Apply-Cursors 137 $false
        $actual = (Get-ItemProperty -Path $cursorKey).Arrow
        if ($actual -ne (Join-Path $root '已生成\137\Arrow.cur')) { throw '指针应用检查失败。' }
        if ([GoldenCursorNative]::SystemArrowWidth() -ne 137) { throw '系统指针实际尺寸检查失败。' }
        Set-Startup $true
        if (-not (Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue)) { throw '开机自启检查失败。' }
        Set-Startup $false
        if (Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue) { throw '关闭开机自启检查失败。' }
        Write-Output 'Applied 137px, enabled and disabled startup successfully.'
    } finally {
        foreach ($role in $roles) { Set-ItemProperty -Path $cursorKey -Name $role -Value $saved[$role] }
        [void][GoldenCursorNative]::SystemParametersInfo(0x57, 0, [IntPtr]::Zero, 2)
        if ($previousRun) { Set-ItemProperty -Path $runKey -Name $runName -Value $previousRun.$runName } else { Set-Startup $false }
    }
    exit 0
}
if ($ApplySize) {
    Apply-Cursors $ApplySize $true
    @{size=$ApplySize} | ConvertTo-Json | Set-Content -LiteralPath $config -Encoding UTF8
    Write-Output "Applied actual cursor width: $([GoldenCursorNative]::SystemArrowWidth())"
    exit 0
}
if ($Startup) {
    try { if (Test-Path -LiteralPath $config) { $s = (Get-Content -LiteralPath $config -Raw -Encoding UTF8 | ConvertFrom-Json).size; Apply-Cursors ([int]$s) $false } } catch { }
    exit
}
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$form = New-Object System.Windows.Forms.Form
$form.Text = '小浣熊鼠标设置'; $form.ClientSize = New-Object System.Drawing.Size(520, 390); $form.StartPosition = 'CenterScreen'; $form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false
$font = New-Object System.Drawing.Font('Microsoft YaHei UI', 10)
$form.Font = $font
$title = New-Object System.Windows.Forms.Label
$title.Text = '小浣熊鼠标设置'; $title.Font = New-Object System.Drawing.Font('Microsoft YaHei UI', 16, [System.Drawing.FontStyle]::Bold); $title.Location = New-Object System.Drawing.Point(22, 18); $title.AutoSize = $true; $form.Controls.Add($title)
$preview = New-Object System.Windows.Forms.PictureBox
$preview.Location = New-Object System.Drawing.Point(370, 54); $preview.Size = New-Object System.Drawing.Size(128, 128); $preview.SizeMode = 'Zoom'; $preview.Image = [System.Drawing.Image]::FromFile((Join-Path $root '素材\Arrow.png')); $form.Controls.Add($preview)
$label = New-Object System.Windows.Forms.Label
$label.Location = New-Object System.Drawing.Point(24, 82); $label.Size = New-Object System.Drawing.Size(335, 30); $form.Controls.Add($label)
$slider = New-Object System.Windows.Forms.TrackBar
$slider.Minimum=32; $slider.Maximum=256; $slider.TickFrequency=32; $slider.SmallChange=1; $slider.LargeChange=16; $slider.Location=New-Object System.Drawing.Point(20, 117); $slider.Size=New-Object System.Drawing.Size(335, 50); $slider.Value=256; $form.Controls.Add($slider)
if (Test-Path -LiteralPath $config) { try { $s=[int](Get-Content -LiteralPath $config -Raw -Encoding UTF8 | ConvertFrom-Json).size; if ($s -ge 32 -and $s -le 256) { $slider.Value=$s } } catch {} }
$label.Text = "鼠标大小：$($slider.Value) 像素（32–256）"
$slider.Add_ValueChanged({ $label.Text = "鼠标大小：$($slider.Value) 像素（32–256）" })
$startupBox = New-Object System.Windows.Forms.CheckBox
$startupBox.Text='登录 Windows 时自动应用小浣熊鼠标'; $startupBox.Location=New-Object System.Drawing.Point(25, 183); $startupBox.AutoSize=$true
$startupBox.Checked = [bool](Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue)
$form.Controls.Add($startupBox)
$hint = New-Object System.Windows.Forms.Label
$hint.Text='调整后点击“应用”。请保留此文件夹的位置。'; $hint.Location=New-Object System.Drawing.Point(25, 222); $hint.Size=New-Object System.Drawing.Size(470, 28); $form.Controls.Add($hint)
$apply = New-Object System.Windows.Forms.Button
$apply.Text='应用'; $apply.Location=New-Object System.Drawing.Point(25, 272); $apply.Size=New-Object System.Drawing.Size(130, 42); $form.Controls.Add($apply)
$restore = New-Object System.Windows.Forms.Button
$restore.Text='恢复安装前鼠标'; $restore.Location=New-Object System.Drawing.Point(171, 272); $restore.Size=New-Object System.Drawing.Size(170, 42); $form.Controls.Add($restore)
$status = New-Object System.Windows.Forms.Label
$status.Text='开机自启选项将在点击“应用”后生效。'; $status.Location=New-Object System.Drawing.Point(25, 330); $status.Size=New-Object System.Drawing.Size(475, 45); $form.Controls.Add($status)
$apply.Add_Click({
    try {
        $apply.Enabled=$false; $restore.Enabled=$false; $status.Text='正在生成并应用鼠标指针……'; $form.Refresh()
        Apply-Cursors $slider.Value $true
        @{size=$slider.Value} | ConvertTo-Json | Set-Content -LiteralPath $config -Encoding UTF8
        Set-Startup $startupBox.Checked
        $status.Text="已应用 $($slider.Value) 像素小浣熊鼠标。"
    } catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '应用失败') | Out-Null; $status.Text='应用失败。' }
    finally { $apply.Enabled=$true; $restore.Enabled=$true }
})
$restore.Add_Click({
    try { Restore-Cursors; $startupBox.Checked=$false; $status.Text='已恢复安装前的鼠标，并关闭金毛开机自启。' }
    catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, '恢复失败') | Out-Null }
})
[void]$form.ShowDialog()
$preview.Image.Dispose(); $font.Dispose(); $form.Dispose()
