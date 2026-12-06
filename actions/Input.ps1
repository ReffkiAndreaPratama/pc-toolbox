# Input ke PC: mouse & keyboard (untuk tab Kontrol)

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class MouseCtrl
{
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, int data, UIntPtr extraInfo);

    public const uint LEFT_DOWN = 0x0002, LEFT_UP = 0x0004;
    public const uint RIGHT_DOWN = 0x0008, RIGHT_UP = 0x0010;
    public const uint WHEEL = 0x0800;

    public static void LeftClick() { mouse_event(LEFT_DOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(LEFT_UP, 0, 0, 0, UIntPtr.Zero); }
    public static void RightClick() { mouse_event(RIGHT_DOWN, 0, 0, 0, UIntPtr.Zero); mouse_event(RIGHT_UP, 0, 0, 0, UIntPtr.Zero); }
    public static void Scroll(int delta) { mouse_event(WHEEL, 0, 0, delta, UIntPtr.Zero); }
}
'@

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class KeySender
{
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct HARDWAREINPUT { public uint uMsg; public ushort wParamL; public ushort wParamH; }
    [StructLayout(LayoutKind.Explicit)]
    struct INPUTUNION
    {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public HARDWAREINPUT hi;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public INPUTUNION u; }

    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    const uint INPUT_KEYBOARD = 1;
    const uint KEYEVENTF_EXTENDEDKEY = 0x0001;
    const uint KEYEVENTF_KEYUP = 0x0002;
    const uint KEYEVENTF_UNICODE = 0x0004;

    static uint ExtendedFlag(ushort vk)
    {
        switch (vk)
        {
            case 0x21: case 0x22: case 0x23: case 0x24: case 0x25: case 0x26: case 0x27: case 0x28:
            case 0x2C: case 0x2D: case 0x2E: case 0x5B: case 0x5C: case 0x5D:
            case 0xA3: case 0xA5: case 0xAD: case 0xAE: case 0xAF: case 0xB0: case 0xB1: case 0xB2: case 0xB3:
                return KEYEVENTF_EXTENDEDKEY;
            default:
                return 0;
        }
    }

    static void Send(ushort vk, ushort scan, uint flags)
    {
        INPUT input = new INPUT();
        input.type = INPUT_KEYBOARD;
        input.u.ki.wVk = vk;
        input.u.ki.wScan = scan;
        input.u.ki.dwFlags = flags;
        SendInput(1, new INPUT[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }

    public static void KeyDown(ushort vk) { Send(vk, 0, ExtendedFlag(vk)); }
    public static void KeyUp(ushort vk) { Send(vk, 0, ExtendedFlag(vk) | KEYEVENTF_KEYUP); }

    public static void SendCombo(ushort[] keys)
    {
        foreach (ushort k in keys) KeyDown(k);
        for (int i = keys.Length - 1; i >= 0; i--) KeyUp(keys[i]);
    }

    public static void SendUnicode(string text)
    {
        foreach (char c in text)
        {
            Send(0, c, KEYEVENTF_UNICODE);
            Send(0, c, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP);
        }
    }
}
'@

$script:KeyMap = @{
    'ctrl' = 0x11; 'control' = 0x11; 'shift' = 0x10; 'alt' = 0x12; 'win' = 0x5B; 'windows' = 0x5B
    'enter' = 0x0D; 'tab' = 0x09; 'esc' = 0x1B; 'escape' = 0x1B; 'space' = 0x20
    'backspace' = 0x08; 'delete' = 0x2E; 'del' = 0x2E; 'insert' = 0x2D
    'up' = 0x26; 'down' = 0x28; 'left' = 0x25; 'right' = 0x27
    'home' = 0x24; 'end' = 0x23; 'pageup' = 0x21; 'pagedown' = 0x22
    'playpause' = 0xB3; 'nexttrack' = 0xB0; 'prevtrack' = 0xB1
    'volumemute' = 0xAD; 'volumedown' = 0xAE; 'volumeup' = 0xAF
}

function ConvertTo-VkList {
    param([string]$Keys)
    $list = [System.Collections.Generic.List[int]]::new()
    foreach ($part in $Keys.Split('+')) {
        $name = $part.Trim().ToLowerInvariant()
        if (-not $name) { continue }
        if ($script:KeyMap.ContainsKey($name)) { $list.Add([int]$script:KeyMap[$name]); continue }
        if ($name -match '^f([1-9]|1[0-9]|2[0-4])$') { $list.Add(0x70 + [int]$Matches[1] - 1); continue }
        if ($name.Length -eq 1) {
            $c = [char]::ToUpperInvariant($name[0])
            if (($c -ge 'A' -and $c -le 'Z') -or ($c -ge '0' -and $c -le '9')) { $list.Add([int]$c); continue }
        }
        throw "Tombol tidak dikenal: '$part'"
    }
    if ($list.Count -eq 0) { throw 'Shortcut kosong' }
    return [System.UInt16[]]$list.ToArray()
}

function Invoke-MouseAction {
    param([int]$X, [int]$Y, [string]$Action, [int]$Delta)
    if ($Action -in @('move', 'click', 'rightclick', 'scroll')) {
        [void][MouseCtrl]::SetCursorPos($X, $Y)
    }
    switch ($Action) {
        'move' { }
        'click' { [MouseCtrl]::LeftClick() }
        'rightclick' { [MouseCtrl]::RightClick() }
        'scroll' {
            if ($Delta -eq 0) { $Delta = -120 }
            [MouseCtrl]::Scroll($Delta)
        }
        default { throw "Aksi mouse tidak dikenal: $Action" }
    }
}

function Invoke-TypeText {
    param([string]$Text)
    if ($Text) { [KeySender]::SendUnicode($Text) }
}

function Invoke-HotkeyCombo {
    param([string]$Keys)
    $vks = ConvertTo-VkList -Keys $Keys
    [KeySender]::SendCombo($vks)
}
