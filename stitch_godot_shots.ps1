Add-Type -AssemblyName System.Drawing
$dir = Join-Path $PSScriptRoot 'godot_shots'
$out = Join-Path $dir 'godot_aquarium_4views.png'
$files = @('shot_daylight.png','shot_golden.png','shot_deepreef.png','shot_closeup.png')
$w = 960; $h = 600
$bmp = New-Object System.Drawing.Bitmap ($w * 2), ($h * 2)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.Clear([System.Drawing.Color]::FromArgb(14,18,26))
for ($i = 0; $i -lt 4; $i++) {
  $p = Join-Path $dir $files[$i]
  if (Test-Path $p) {
    $img = [System.Drawing.Image]::FromFile($p)
    $g.DrawImage($img, ($i % 2) * $w, [math]::Floor($i / 2) * $h, $w, $h)
    $img.Dispose()
  }
}
$g.Dispose()
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
Write-Output "Saved $out"
