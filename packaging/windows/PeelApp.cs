using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Drawing.Text;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace PeelWindows
{
    static class Native
    {
        public const int WS_EX_LAYERED = 0x00080000;
        public const int WS_EX_TOOLWINDOW = 0x00000080;
        public const int WS_EX_TOPMOST = 0x00000008;
        public const int ULW_ALPHA = 0x02;
        public const byte AC_SRC_OVER = 0x00;
        public const byte AC_SRC_ALPHA = 0x01;
        public const int WM_HOTKEY = 0x0312;
        public const int WM_NCLBUTTONDOWN = 0xA1;
        public const int HTCAPTION = 0x02;
        public const int MOD_ALT = 0x0001;
        public const int MOD_CONTROL = 0x0002;
        public const int MOD_NOREPEAT = 0x4000;
        public const int VK_SPACE = 0x20;
        public const int HOTKEY_ID = 0x5045;

        [StructLayout(LayoutKind.Sequential)]
        public struct POINT { public int x; public int y; public POINT(int x, int y) { this.x = x; this.y = y; } }
        [StructLayout(LayoutKind.Sequential)]
        public struct SIZE { public int cx; public int cy; public SIZE(int cx, int cy) { this.cx = cx; this.cy = cy; } }
        [StructLayout(LayoutKind.Sequential, Pack = 1)]
        public struct BLENDFUNCTION { public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat; }

        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pprSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
        [DllImport("user32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll", ExactSpelling = true)]
        public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern IntPtr CreateCompatibleDC(IntPtr hDC);
        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll", ExactSpelling = true)]
        public static extern IntPtr SelectObject(IntPtr hDC, IntPtr hObject);
        [DllImport("gdi32.dll", ExactSpelling = true, SetLastError = true)]
        public static extern bool DeleteObject(IntPtr hObject);
        [DllImport("user32.dll")]
        public static extern bool RegisterHotKey(IntPtr hWnd, int id, int fsModifiers, int vk);
        [DllImport("user32.dll")]
        public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);
        [DllImport("user32.dll")]
        public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")]
        public static extern bool ReleaseCapture();
        [DllImport("user32.dll")]
        public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, int wParam, int lParam);
        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        public static string[] GetSelectedExplorerFiles()
        {
            List<string> results = new List<string>();
            try
            {
                IntPtr fg = GetForegroundWindow();
                Type shellType = Type.GetTypeFromProgID("Shell.Application");
                if (shellType == null) return results.ToArray();
                dynamic shell = Activator.CreateInstance(shellType);
                dynamic windows = shell.Windows();
                int count = windows.Count;
                for (int i = 0; i < count; i++)
                {
                    dynamic w = null;
                    try { w = windows.Item(i); } catch { continue; }
                    if (w == null) continue;
                    try
                    {
                        IntPtr hwnd = new IntPtr((long)w.HWND);
                        if (hwnd != fg) continue;
                        dynamic doc = w.Document;
                        dynamic items = doc.SelectedItems();
                        int ic = items.Count;
                        for (int j = 0; j < ic; j++)
                        {
                            string p = items.Item(j).Path;
                            if (!string.IsNullOrEmpty(p) && (File.Exists(p) || Directory.Exists(p)))
                                results.Add(p);
                        }
                        if (results.Count > 0) return results.ToArray();
                    }
                    catch { }
                }
            }
            catch { }
            return results.ToArray();
        }

        public static GraphicsPath RoundedRect(RectangleF bounds, float radius)
        {
            float d = radius * 2f;
            GraphicsPath path = new GraphicsPath();
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
        }

        public static Icon CreatePeelIcon()
        {
            using (Bitmap bmp = new Bitmap(64, 64, PixelFormat.Format32bppArgb))
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.Clear(Color.Transparent);
                using (GraphicsPath bg = RoundedRect(new RectangleF(2, 2, 60, 60), 15))
                using (LinearGradientBrush br = new LinearGradientBrush(new Rectangle(0, 0, 64, 64), Color.FromArgb(46, 48, 56), Color.FromArgb(18, 19, 24), 45f))
                using (Pen border = new Pen(Color.FromArgb(90, 255, 255, 255), 1.5f))
                {
                    g.FillPath(br, bg);
                    g.DrawPath(border, bg);
                }
                RectangleF ring = new RectangleF(14, 14, 36, 36);
                for (int i = 0; i < 5; i++)
                {
                    float start = -90f + i * 72f + 5f;
                    Color c = (i == 0) ? Color.FromArgb(255, 94, 26) : Color.FromArgb(120, 126, 142);
                    using (Pen p = new Pen(c, 9.2f))
                        g.DrawArc(p, ring, start, 62f);
                }
                return Icon.FromHandle(bmp.GetHicon());
            }
        }
    }

    static class PeelPaths
    {
        public static string AppDir { get { return AppDomain.CurrentDomain.BaseDirectory; } }
        public static string CliPath { get { return Path.Combine(AppDir, "peel.exe"); } }
        public static string StateDir
        {
            get
            {
                string d = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Peel");
                if (!Directory.Exists(d)) Directory.CreateDirectory(d);
                return d;
            }
        }
        public static string SeenFile { get { return Path.Combine(StateDir, "tutorial_seen_v2.flag"); } }
        public static bool HasSeenTutorial() { return File.Exists(SeenFile); }
        public static void MarkTutorialSeen() { try { File.WriteAllText(SeenFile, "1"); } catch { } }
    }

    class PetalAction
    {
        public string Label;
        public string Sub;
        public string Cmd; // exact peel.exe command args template ({0}=file)
        public PetalAction(string label, string sub, string cmd)
        {
            Label = label; Sub = sub; Cmd = cmd;
        }
    }

    /// <summary>
    /// Smooth, per-pixel alpha layered radial wheel (no jagged CreateRoundRectRgn).
    /// Supports real Gaussian-style drop shadow, 60fps hover lerp, smooth drag-to-move,
    /// File Explorer selection capture, and verified peel.exe commands only.
    /// </summary>
    class WheelForm : Form
    {
        private const int W = 480;
        private const int H = 480;
        private const float CX = 240f;
        private const float CY = 232f;
        private const float R_IN = 66f;
        private const float R_OUT = 152f;

        private readonly Color _orange = Color.FromArgb(255, 94, 26);
        private readonly Action _onTutorial;
        private readonly Action _onShutDown;
        private readonly System.Windows.Forms.Timer _animTimer;

        private List<string> _files = new List<string>();
        private List<PetalAction> _actions = new List<PetalAction>();
        private float[] _hoverAnim = new float[8];
        private int _hoverIndex = -1;
        private int _mode = 0; // 0=Convert, 1=Tools
        private bool _busy = false;
        private float _popAnim = 0f;
        private float _spinAngle = 0f;
        private string _status = "Drop files here";
        private string _statusDetail = "or click center";
        private string _lastOutputDir = null;
        private bool _isSuccess = false;
        private Process _currentProc = null;

        private RectangleF _tabConvert = new RectangleF(142, 410, 96, 32);
        private RectangleF _tabTools = new RectangleF(244, 410, 82, 32);
        private RectangleF _btnGuide = new RectangleF(52, 26, 62, 26);
        private RectangleF _btnHide = new RectangleF(366, 26, 62, 26);
        private RectangleF _btnShut = new RectangleF(346, 410, 88, 32);
        private RectangleF _btnOpenFolder = new RectangleF(52, 410, 84, 32);

        public WheelForm(Action onTutorial, Action onShutDown)
        {
            _onTutorial = onTutorial;
            _onShutDown = onShutDown;

            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            Size = new Size(W, H);
            TopMost = true;
            ShowInTaskbar = false;
            AllowDrop = true;
            KeyPreview = true;

            DragEnter += (s, e) => { if (e.Data.GetDataPresent(DataFormats.FileDrop)) e.Effect = DragDropEffects.Copy; };
            DragDrop += (s, e) => {
                string[] dropped = e.Data.GetData(DataFormats.FileDrop) as string[];
                if (dropped != null && dropped.Length > 0) SetFiles(dropped);
            };
            MouseMove += OnMouseMoveHandler;
            MouseLeave += (s, e) => { _hoverIndex = -1; Cursor = Cursors.Default; };
            MouseDown += OnMouseDownHandler;
            KeyDown += (s, e) => { if (e.KeyCode == Keys.Escape) Hide(); };

            _animTimer = new System.Windows.Forms.Timer { Interval = 16 };
            _animTimer.Tick += OnAnimTick;
            RebuildActions();
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= Native.WS_EX_LAYERED | Native.WS_EX_TOOLWINDOW | Native.WS_EX_TOPMOST;
                return cp;
            }
        }

        public void SetFiles(IEnumerable<string> files)
        {
            _files.Clear();
            _isSuccess = false;
            foreach (string f in files)
                if (File.Exists(f) || Directory.Exists(f)) _files.Add(f);

            if (_files.Count == 1)
            {
                _status = Path.GetFileName(_files[0]);
                try
                {
                    if (File.Exists(_files[0]))
                    {
                        long len = new FileInfo(_files[0]).Length;
                        _statusDetail = FormatBytes(len);
                    }
                    else _statusDetail = "folder";
                }
                catch { _statusDetail = "ready"; }
            }
            else if (_files.Count > 1)
            {
                _status = _files.Count + " files";
                _statusDetail = "ready to run";
            }
            else
            {
                _status = "Drop files here";
                _statusDetail = "or click center";
            }
            _mode = 0;
            RebuildActions();
            RenderLayered();
        }

        public void SummonAtCursor()
        {
            Point pt = Cursor.Position;
            Rectangle wa = Screen.FromPoint(pt).WorkingArea;
            int x = Math.Max(wa.Left + 8, Math.Min(wa.Right - W - 8, pt.X - W / 2));
            int y = Math.Max(wa.Top + 8, Math.Min(wa.Bottom - H - 8, pt.Y - H / 2));
            Location = new Point(x, y);
            _popAnim = 0.72f;
            Show();
            BringToFront();
            Native.SetForegroundWindow(Handle);
            Focus();
            _animTimer.Start();
            RenderLayered();
        }

        public new void Hide()
        {
            _animTimer.Stop();
            base.Hide();
        }

        public void CancelRunning()
        {
            try { if (_currentProc != null && !_currentProc.HasExited) _currentProc.Kill(); } catch { }
        }

        private void OnAnimTick(object sender, EventArgs e)
        {
            if (!Visible) { _animTimer.Stop(); return; }
            bool changed = false;

            if (_popAnim < 0.999f)
            {
                _popAnim += (1f - _popAnim) * 0.28f;
                if (_popAnim > 0.999f) _popAnim = 1f;
                changed = true;
            }
            if (_busy)
            {
                _spinAngle = (_spinAngle + 6f) % 360f;
                changed = true;
            }
            for (int i = 0; i < _actions.Count; i++)
            {
                float target = (i == _hoverIndex) ? 1f : 0f;
                float diff = target - _hoverAnim[i];
                if (Math.Abs(diff) > 0.01f)
                {
                    _hoverAnim[i] += diff * 0.30f;
                    changed = true;
                }
                else _hoverAnim[i] = target;
            }
            if (changed) RenderLayered();
        }

        private void RebuildActions()
        {
            _actions.Clear();
            string ext = (_files.Count > 0) ? Path.GetExtension(_files[0]).ToLowerInvariant().TrimStart('.') : "";

            bool isVideo = (ext == "mp4" || ext == "mov" || ext == "mkv" || ext == "avi" || ext == "wmv" || ext == "webm" || ext == "m4v" || ext == "flv" || ext == "ts" || ext == "3gp");
            bool isAudio = (ext == "mp3" || ext == "m4a" || ext == "wav" || ext == "flac" || ext == "ogg" || ext == "opus" || ext == "aiff" || ext == "aac" || ext == "wma");
            bool isSub = (ext == "srt" || ext == "vtt");
            bool isArc = (ext == "zip" || ext == "tar" || ext == "gz" || ext == "tgz");
            bool isMd = (ext == "md" || ext == "markdown");
            bool isTable = (ext == "csv" || ext == "tsv");
            bool isPdf = (ext == "pdf");
            bool isDocx = (ext == "docx");

            if (_mode == 1)
            {
                if (isVideo)
                {
                    _actions.Add(new PetalAction("SHRINK 50%", "half size", "compress \"{0}\" --target-pct 50"));
                    _actions.Add(new PetalAction("10 MB", "target size", "compress \"{0}\" --target-bytes 10485760"));
                    _actions.Add(new PetalAction("TRIM", "cut clip", "__TRIM__"));
                    _actions.Add(new PetalAction("SPEED", "0.5x–2x", "__SPEED__"));
                    _actions.Add(new PetalAction("MUTE", "drop audio", "mute \"{0}\""));
                    _actions.Add(new PetalAction("SNAP", "PNG frame", "snapshot \"{0}\""));
                    _actions.Add(new PetalAction("CLEAN", "strip tags", "strip-metadata \"{0}\""));
                }
                else if (isAudio)
                {
                    _actions.Add(new PetalAction("SHRINK 50%", "smaller copy", "compress \"{0}\" --target-pct 50"));
                    _actions.Add(new PetalAction("TRIM", "cut clip", "__TRIM__"));
                    _actions.Add(new PetalAction("NORM", "-16 LUFS", "normalize \"{0}\""));
                    _actions.Add(new PetalAction("VISUAL", "waveform MP4", "visualize \"{0}\""));
                    _actions.Add(new PetalAction("CLEAN", "strip tags", "strip-metadata \"{0}\""));
                    _actions.Add(new PetalAction("ZIP", "pack archive", "archive \"{0}\" --to zip"));
                }
                else if (isPdf)
                {
                    if (_files.Count >= 2)
                        _actions.Add(new PetalAction("MERGE", "combine PDFs", "__PDF_MERGE__"));
                    _actions.Add(new PetalAction("SPLIT", "1 PDF/page", "pdf-split \"{0}\""));
                    _actions.Add(new PetalAction("ZIP", "pack archive", "archive \"{0}\" --to zip"));
                }
                else if (isArc)
                {
                    _actions.Add(new PetalAction("EXTRACT", "to folder", "extract \"{0}\""));
                    _actions.Add(new PetalAction("CLEAN NAME", "kebab-case", "clean-names \"{0}\""));
                }
                else if (ext == "svg")
                {
                    _actions.Add(new PetalAction("MINIFY", "clean SVG", "optimize-svg \"{0}\""));
                    _actions.Add(new PetalAction("ZIP", "pack archive", "archive \"{0}\" --to zip"));
                }
                else if (isDocx)
                {
                    _actions.Add(new PetalAction("TO TXT", "plain text", "docx-txt \"{0}\""));
                    _actions.Add(new PetalAction("ZIP", "pack archive", "archive \"{0}\" --to zip"));
                }
                else
                {
                    _actions.Add(new PetalAction("SHRINK 50%", "smaller copy", "compress \"{0}\" --target-pct 50"));
                    _actions.Add(new PetalAction("2 MB", "target size", "compress \"{0}\" --target-bytes 2097152"));
                    _actions.Add(new PetalAction("SCAN QR", "read QR code", "__QR__"));
                    _actions.Add(new PetalAction("CLEAN", "strip tags", "strip-metadata \"{0}\""));
                    _actions.Add(new PetalAction("ZIP", "pack archive", "archive \"{0}\" --to zip"));
                }
                return;
            }

            if (isVideo)
            {
                _actions.Add(new PetalAction("MP4", "H.264", "convert \"{0}\" --to mp4"));
                _actions.Add(new PetalAction("H.265", "smaller HEVC", "convert \"{0}\" --to h265"));
                _actions.Add(new PetalAction("AV1", "smallest", "convert \"{0}\" --to av1"));
                _actions.Add(new PetalAction("WEBM", "VP9 web", "convert \"{0}\" --to webm"));
                _actions.Add(new PetalAction("MOV", "QuickTime", "convert \"{0}\" --to mov"));
                _actions.Add(new PetalAction("GIF", "loop clip", "convert \"{0}\" --to gif"));
                _actions.Add(new PetalAction("MP3", "audio only", "convert \"{0}\" --to mp3"));
            }
            else if (isAudio)
            {
                _actions.Add(new PetalAction("MP3", "universal", "convert \"{0}\" --to mp3"));
                _actions.Add(new PetalAction("M4A", "AAC", "convert \"{0}\" --to m4a"));
                _actions.Add(new PetalAction("WAV", "uncompressed", "convert \"{0}\" --to wav"));
                _actions.Add(new PetalAction("FLAC", "lossless", "convert \"{0}\" --to flac"));
                _actions.Add(new PetalAction("OPUS", "compact", "convert \"{0}\" --to opus"));
                _actions.Add(new PetalAction("OGG", "open web", "convert \"{0}\" --to ogg"));
            }
            else if (isPdf)
            {
                if (_files.Count >= 2)
                    _actions.Add(new PetalAction("MERGE", "combine PDFs", "__PDF_MERGE__"));
                _actions.Add(new PetalAction("SPLIT", "1 PDF/page", "pdf-split \"{0}\""));
                _actions.Add(new PetalAction("ZIP", "archive", "archive \"{0}\" --to zip"));
            }
            else if (isDocx)
            {
                _actions.Add(new PetalAction("TXT", "plain text", "docx-txt \"{0}\""));
                _actions.Add(new PetalAction("ZIP", "archive", "archive \"{0}\" --to zip"));
            }
            else if (isSub)
            {
                _actions.Add(new PetalAction("SRT", "subtitles", "convert \"{0}\" --to srt"));
                _actions.Add(new PetalAction("VTT", "web captions", "convert \"{0}\" --to vtt"));
                _actions.Add(new PetalAction("TXT", "plain text", "sub-txt \"{0}\""));
                _actions.Add(new PetalAction("ZIP", "archive", "archive \"{0}\" --to zip"));
            }
            else if (isMd)
            {
                _actions.Add(new PetalAction("HTML", "web page", "md-html \"{0}\""));
                _actions.Add(new PetalAction("ZIP", "archive", "archive \"{0}\" --to zip"));
            }
            else if (isTable)
            {
                if (ext == "csv") _actions.Add(new PetalAction("TSV", "tab-separated", "table \"{0}\" --to tsv"));
                else _actions.Add(new PetalAction("CSV", "comma-separated", "table \"{0}\" --to csv"));
                _actions.Add(new PetalAction("ZIP", "archive", "archive \"{0}\" --to zip"));
            }
            else if (isArc)
            {
                _actions.Add(new PetalAction("EXTRACT", "unzip here", "extract \"{0}\""));
                _actions.Add(new PetalAction("ZIP", "repack ZIP", "archive \"{0}\" --to zip"));
                _actions.Add(new PetalAction("TAR.GZ", "pack tar.gz", "archive \"{0}\" --to targz"));
            }
            else
            {
                _actions.Add(new PetalAction("JPG", "universal", "convert \"{0}\" --to jpg"));
                _actions.Add(new PetalAction("PNG", "lossless", "convert \"{0}\" --to png"));
                _actions.Add(new PetalAction("WEBP", "smaller web", "convert \"{0}\" --to webp"));
                _actions.Add(new PetalAction("TIFF", "archival", "convert \"{0}\" --to tiff"));
                _actions.Add(new PetalAction("BMP", "bitmap", "convert \"{0}\" --to bmp"));
                _actions.Add(new PetalAction("GIF", "graphic", "convert \"{0}\" --to gif"));
                _actions.Add(new PetalAction("PDF", "document", "image-to-pdf \"{0}\""));
            }
        }

        private int HitTestPetal(Point pt)
        {
            float dx = pt.X - CX, dy = pt.Y - CY;
            double dist = Math.Sqrt(dx * dx + dy * dy);
            if (dist < R_IN || dist > R_OUT) return -1;
            double ang = (Math.Atan2(dy, dx) * 180.0 / Math.PI) + 90.0;
            if (ang < 0) ang += 360.0;
            float step = 360f / _actions.Count;
            double shifted = (ang + step / 2.0) % 360.0;
            return Math.Min(_actions.Count - 1, (int)(shifted / step));
        }

        private void RenderLayered()
        {
            if (!IsHandleCreated) return;
            using (Bitmap bmp = new Bitmap(W, H, PixelFormat.Format32bppArgb))
            {
                using (Graphics g = Graphics.FromImage(bmp))
                {
                    g.SmoothingMode = SmoothingMode.HighQuality;
                    g.CompositingQuality = CompositingQuality.HighQuality;
                    g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                    g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
                    g.Clear(Color.Transparent);

                    // Soft radial shadow behind the entire floating glass card
                    for (int s = 18; s >= 1; s -= 3)
                    {
                        RectangleF sr = new RectangleF(24 - s * 0.5f, 18 - s * 0.4f + 6f, W - 48 + s, H - 36 + s * 0.8f);
                        using (GraphicsPath sp = Native.RoundedRect(sr, 36 + s * 0.4f))
                        using (SolidBrush sb = new SolidBrush(Color.FromArgb(11, 0, 0, 0)))
                            g.FillPath(sb, sp);
                    }

                    // Main translucent frosted dark glass shell (with subtle pop-in scale)
                    float scale = _popAnim;
                    g.TranslateTransform(CX, CY);
                    g.ScaleTransform(scale, scale);
                    g.TranslateTransform(-CX, -CY);

                    RectangleF card = new RectangleF(26, 12, W - 52, H - 24);
                    using (GraphicsPath cp = Native.RoundedRect(card, 36))
                    using (LinearGradientBrush cb = new LinearGradientBrush(card, Color.FromArgb(236, 30, 32, 40), Color.FromArgb(238, 17, 18, 24), 90f))
                    using (Pen rim = new Pen(Color.FromArgb(52, 255, 255, 255), 1.3f))
                    {
                        g.FillPath(cb, cp);
                        g.DrawPath(rim, cp);
                    }

                    // Header bar (draggable area!)
                    DrawPill(g, _btnGuide, "Guide", Color.FromArgb(50, 255, 255, 255), Color.FromArgb(230, 232, 238));
                    DrawPill(g, _btnHide, "Hide", Color.FromArgb(50, 255, 255, 255), Color.FromArgb(200, 204, 214));

                    using (Font hf = new Font("Segoe UI", 8.2f, FontStyle.Bold))
                    using (SolidBrush hb = new SolidBrush(Color.FromArgb(155, 160, 174)))
                    {
                        string title = "DRAG TO MOVE · CTRL+ALT+SPACE";
                        SizeF sz = g.MeasureString(title, hf);
                        g.DrawString(title, hf, hb, (W - sz.Width) / 2f, 32f);
                    }

                    // Smooth radial petals with animated hover lift
                    float step = 360f / _actions.Count;
                    float gap = 3.2f;
                    for (int i = 0; i < _actions.Count; i++)
                    {
                        float h = _hoverAnim[i];
                        float start = -90f - step / 2f + i * step + gap / 2f;
                        float sweep = step - gap;
                        float ro = R_OUT + h * 7f;
                        float ri = R_IN - h * 2f;

                        using (GraphicsPath petal = new GraphicsPath())
                        {
                            petal.AddArc(CX - ro, CY - ro, ro * 2, ro * 2, start, sweep);
                            petal.AddArc(CX - ri, CY - ri, ri * 2, ri * 2, start + sweep, -sweep);
                            petal.CloseFigure();

                            int rr = (int)(44 + h * (255 - 44));
                            int gg = (int)(46 + h * (94 - 46));
                            int bb = (int)(56 + h * (26 - 56));
                            using (SolidBrush br = new SolidBrush(Color.FromArgb(242, rr, gg, bb)))
                            using (Pen pen = new Pen(Color.FromArgb((int)(42 + h * 160), 255, (int)(255 - h * 70), (int)(255 - h * 120)), 1.2f + h * 0.8f))
                            {
                                g.FillPath(br, petal);
                                g.DrawPath(pen, petal);
                            }
                        }

                        double mid = (start + sweep / 2f) * Math.PI / 180.0;
                        float rMid = (ri + ro) / 2f;
                        float lx = CX + (float)Math.Cos(mid) * rMid;
                        float ly = CY + (float)Math.Sin(mid) * rMid;
                        using (Font lf = new Font("Segoe UI", _actions[i].Label.Length > 7 ? 7.8f : 9.8f, FontStyle.Bold))
                        using (SolidBrush tb = new SolidBrush(Color.White))
                        {
                            SizeF s = g.MeasureString(_actions[i].Label, lf);
                            g.DrawString(_actions[i].Label, lf, tb, lx - s.Width / 2f, ly - s.Height / 2f);
                        }
                    }

                    // Center glass hub (also draggable when files are loaded!)
                    using (SolidBrush cb = new SolidBrush(Color.FromArgb(248, 22, 24, 30)))
                    using (Pen cp = new Pen(_isSuccess ? Color.FromArgb(210, 48, 209, 88) : (_busy ? _orange : Color.FromArgb(65, 255, 255, 255)), 1.6f))
                    {
                        g.FillEllipse(cb, CX - 58, CY - 58, 116, 116);
                        g.DrawEllipse(cp, CX - 58, CY - 58, 116, 116);
                    }
                    if (_busy)
                    {
                        using (Pen spin = new Pen(_orange, 3.2f))
                            g.DrawArc(spin, CX - 58, CY - 58, 116, 116, _spinAngle, 95f);
                    }

                    string ct = _busy ? "Working…" : (_hoverIndex >= 0 ? _actions[_hoverIndex].Label : (_files.Count > 0 ? ShortName(_status, 13) : "DROP FILES"));
                    string cs = _busy ? "please wait" : (_hoverIndex >= 0 ? _actions[_hoverIndex].Sub : _statusDetail);
                    using (Font tf = new Font("Segoe UI", ct.Length > 9 ? 8.8f : 10.2f, FontStyle.Bold))
                    using (Font sf = new Font("Segoe UI", 8.0f, FontStyle.Regular))
                    using (SolidBrush tb = new SolidBrush(_isSuccess ? Color.FromArgb(80, 224, 122) : (_hoverIndex >= 0 ? Color.FromArgb(255, 140, 82) : Color.White)))
                    using (SolidBrush sb = new SolidBrush(Color.FromArgb(182, 186, 198)))
                    {
                        SizeF ts = g.MeasureString(ct, tf);
                        SizeF ss = g.MeasureString(cs, sf);
                        g.DrawString(ct, tf, tb, CX - ts.Width / 2f, CY - ts.Height + 1);
                        g.DrawString(cs, sf, sb, CX - ss.Width / 2f, CY + 4);
                    }

                    // Bottom bar pills
                    if (!string.IsNullOrEmpty(_lastOutputDir))
                        DrawPill(g, _btnOpenFolder, "Open folder", Color.FromArgb(42, 48, 209, 88), Color.FromArgb(115, 232, 148));
                    DrawPill(g, _tabConvert, "Convert", _mode == 0 ? _orange : Color.FromArgb(48, 255, 255, 255), Color.White);
                    DrawPill(g, _tabTools, "Tools", _mode == 1 ? _orange : Color.FromArgb(48, 255, 255, 255), Color.White);
                    DrawPill(g, _btnShut, "Shut Down", Color.FromArgb(165, 92, 28, 30), Color.FromArgb(255, 172, 172));
                }

                IntPtr screenDc = Native.GetDC(IntPtr.Zero);
                IntPtr memDc = Native.CreateCompatibleDC(screenDc);
                IntPtr hBitmap = IntPtr.Zero;
                IntPtr oldBitmap = IntPtr.Zero;
                try
                {
                    hBitmap = bmp.GetHbitmap(Color.FromArgb(0));
                    oldBitmap = Native.SelectObject(memDc, hBitmap);
                    Native.SIZE size = new Native.SIZE(W, H);
                    Native.POINT srcPt = new Native.POINT(0, 0);
                    Native.POINT topPos = new Native.POINT(Left, Top);
                    Native.BLENDFUNCTION blend = new Native.BLENDFUNCTION
                    {
                        BlendOp = Native.AC_SRC_OVER,
                        BlendFlags = 0,
                        SourceConstantAlpha = (byte)Math.Min(255, Math.Max(40, (int)(_popAnim * 255))),
                        AlphaFormat = Native.AC_SRC_ALPHA
                    };
                    Native.UpdateLayeredWindow(Handle, screenDc, ref topPos, ref size, memDc, ref srcPt, 0, ref blend, Native.ULW_ALPHA);
                }
                finally
                {
                    Native.ReleaseDC(IntPtr.Zero, screenDc);
                    if (hBitmap != IntPtr.Zero)
                    {
                        Native.SelectObject(memDc, oldBitmap);
                        Native.DeleteObject(hBitmap);
                    }
                    Native.DeleteDC(memDc);
                }
            }
        }

        private void DrawPill(Graphics g, RectangleF r, string text, Color bg, Color fg)
        {
            using (GraphicsPath p = Native.RoundedRect(r, r.Height / 2f))
            using (SolidBrush b = new SolidBrush(bg))
            using (Font f = new Font("Segoe UI", 8.8f, FontStyle.Bold))
            using (SolidBrush tb = new SolidBrush(fg))
            {
                g.FillPath(b, p);
                SizeF s = g.MeasureString(text, f);
                g.DrawString(text, f, tb, r.X + (r.Width - s.Width) / 2f, r.Y + (r.Height - s.Height) / 2f);
            }
        }

        private static string ShortName(string s, int max)
        {
            return (s.Length <= max) ? s : s.Substring(0, max - 1) + "…";
        }

        private static string FormatBytes(long b)
        {
            if (b < 1024) return b + " B";
            if (b < 1024 * 1024) return (b / 1024.0).ToString("0.0") + " KB";
            return (b / (1024.0 * 1024.0)).ToString("0.0") + " MB";
        }

        private void OnMouseMoveHandler(object sender, MouseEventArgs e)
        {
            int hit = HitTestPetal(e.Location);
            _hoverIndex = hit;
            bool overBtn = (hit >= 0) || _tabConvert.Contains(e.Location) || _tabTools.Contains(e.Location) ||
                           _btnGuide.Contains(e.Location) || _btnHide.Contains(e.Location) || _btnShut.Contains(e.Location) ||
                           (!string.IsNullOrEmpty(_lastOutputDir) && _btnOpenFolder.Contains(e.Location));
            Cursor = overBtn ? Cursors.Hand : Cursors.SizeAll;
        }

        private void OnMouseDownHandler(object sender, MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            if (_btnHide.Contains(e.Location)) { Hide(); return; }
            if (_btnGuide.Contains(e.Location)) { if (_onTutorial != null) _onTutorial(); return; }
            if (_btnShut.Contains(e.Location)) { if (_onShutDown != null) _onShutDown(); return; }
            if (_tabConvert.Contains(e.Location)) { _mode = 0; RebuildActions(); RenderLayered(); return; }
            if (_tabTools.Contains(e.Location)) { _mode = 1; RebuildActions(); RenderLayered(); return; }
            if (!string.IsNullOrEmpty(_lastOutputDir) && _btnOpenFolder.Contains(e.Location))
            {
                try { Process.Start("explorer.exe", "\"" + _lastOutputDir + "\""); } catch { }
                return;
            }

            int hit = HitTestPetal(e.Location);
            if (hit >= 0 && !_busy)
            {
                if (_files.Count == 0) { PickFiles(); return; }
                RunAction(_actions[hit]);
                return;
            }

            // Clicking empty center opens picker; dragging center/header/outer frame moves the wheel smoothly!
            double distCenter = Math.Sqrt(Math.Pow(e.X - CX, 2) + Math.Pow(e.Y - CY, 2));
            if (_files.Count == 0 && distCenter < 56)
            {
                PickFiles();
                return;
            }

            // Smooth OS-native drag-to-move anywhere else on the wheel
            Native.ReleaseCapture();
            Native.SendMessage(Handle, Native.WM_NCLBUTTONDOWN, Native.HTCAPTION, 0);
        }

        private void PickFiles()
        {
            using (OpenFileDialog dlg = new OpenFileDialog())
            {
                dlg.Multiselect = true;
                dlg.Title = "Choose file(s) for Peel";
                if (dlg.ShowDialog(this) == DialogResult.OK && dlg.FileNames.Length > 0)
                    SetFiles(dlg.FileNames);
            }
        }

        private void RunAction(PetalAction act)
        {
            if (!File.Exists(PeelPaths.CliPath))
            {
                MessageBox.Show("peel.exe was not found next to PeelApp.exe. Please reinstall Peel.", "Peel", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }

            if (act.Cmd == "__TRIM__")
            {
                using (Form dlg = new Form { Text = "Trim Media", Size = new Size(340, 190), StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, BackColor = Color.FromArgb(26, 28, 34), ForeColor = Color.White })
                {
                    Label l1 = new Label { Text = "Start (sec):", Left = 22, Top = 26, Width = 96 };
                    TextBox t1 = new TextBox { Text = "0", Left = 124, Top = 22, Width = 172 };
                    Label l2 = new Label { Text = "End (sec):", Left = 22, Top = 64, Width = 96 };
                    TextBox t2 = new TextBox { Text = "10", Left = 124, Top = 60, Width = 172 };
                    Button ok = new Button { Text = "Trim", DialogResult = DialogResult.OK, Left = 200, Top = 104, Width = 96, Height = 34, FlatStyle = FlatStyle.Flat, BackColor = _orange, ForeColor = Color.White };
                    ok.FlatAppearance.BorderSize = 0;
                    dlg.Controls.AddRange(new Control[] { l1, t1, l2, t2, ok });
                    dlg.AcceptButton = ok;
                    if (dlg.ShowDialog(this) != DialogResult.OK) return;
                    double s, e;
                    if (!double.TryParse(t1.Text, out s) || !double.TryParse(t2.Text, out e) || e <= s)
                    {
                        MessageBox.Show("Please enter valid start and end times (end > start).", "Peel", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                        return;
                    }
                    act = new PetalAction("TRIM", "cutting", "trim \"{0}\" --start " + s + " --end " + e);
                }
            }
            else if (act.Cmd == "__SPEED__")
            {
                using (Form dlg = new Form { Text = "Video Speed", Size = new Size(340, 158), StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, BackColor = Color.FromArgb(26, 28, 34), ForeColor = Color.White })
                {
                    Label l1 = new Label { Text = "Speed factor:", Left = 22, Top = 26, Width = 100 };
                    ComboBox cb = new ComboBox { Left = 126, Top = 22, Width = 170, DropDownStyle = ComboBoxStyle.DropDownList };
                    cb.Items.AddRange(new object[] { "0.5", "0.75", "1.25", "1.5", "2.0", "3.0" });
                    cb.SelectedIndex = 3;
                    Button ok = new Button { Text = "Apply", DialogResult = DialogResult.OK, Left = 200, Top = 68, Width = 96, Height = 34, FlatStyle = FlatStyle.Flat, BackColor = _orange, ForeColor = Color.White };
                    ok.FlatAppearance.BorderSize = 0;
                    dlg.Controls.AddRange(new Control[] { l1, cb, ok });
                    dlg.AcceptButton = ok;
                    if (dlg.ShowDialog(this) != DialogResult.OK) return;
                    act = new PetalAction("SPEED", cb.SelectedItem + "x", "speed \"{0}\" --factor " + cb.SelectedItem);
                }
            }
            else if (act.Cmd == "__PDF_MERGE__")
            {
                string joined = "";
                foreach (string f in _files) joined += "\"" + f + "\" ";
                RunBatchSingleCommand(act.Label, "pdf-merge " + joined.Trim(), Path.GetDirectoryName(_files[0]), false);
                return;
            }
            else if (act.Cmd == "__QR__")
            {
                RunBatchSingleCommand("SCAN QR", string.Format("scan-qr \"{0}\"", _files[0]), Path.GetDirectoryName(_files[0]), true);
                return;
            }

            _busy = true;
            _isSuccess = false;
            _status = act.Label;
            _statusDetail = "working…";
            RenderLayered();

            List<string> filesCopy = new List<string>(_files);
            string firstDir = Path.GetDirectoryName(filesCopy[0]);

            ThreadPool.QueueUserWorkItem(_ =>
            {
                int ok = 0, fail = 0;
                string lastErr = "";
                foreach (string f in filesCopy)
                {
                    string args = string.Format(act.Cmd, f);
                    try
                    {
                        ProcessStartInfo psi = new ProcessStartInfo(PeelPaths.CliPath, args);
                        psi.UseShellExecute = false;
                        psi.CreateNoWindow = true;
                        psi.RedirectStandardOutput = true;
                        psi.RedirectStandardError = true;
                        using (Process p = Process.Start(psi))
                        {
                            _currentProc = p;
                            string err = p.StandardError.ReadToEnd();
                            string so = p.StandardOutput.ReadToEnd();
                            p.WaitForExit();
                            if (p.ExitCode == 0) ok++;
                            else { fail++; lastErr = string.IsNullOrWhiteSpace(err) ? so : err; }
                        }
                    }
                    catch (Exception ex) { fail++; lastErr = ex.Message; }
                    finally { _currentProc = null; }
                }

                BeginInvoke((MethodInvoker)delegate
                {
                    _busy = false;
                    _lastOutputDir = firstDir;
                    if (fail == 0)
                    {
                        _isSuccess = true;
                        _status = "Saved " + ok + (ok == 1 ? " file" : " files");
                        _statusDetail = "click Open folder";
                    }
                    else
                    {
                        _isSuccess = false;
                        _status = "Error";
                        _statusDetail = "see message";
                        MessageBox.Show("Peel couldn't complete that action:\n\n" + lastErr.Trim(), "Peel", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                    RenderLayered();
                });
            });
        }

        private void RunBatchSingleCommand(string label, string args, string outDir, bool showOutputAndCopy)
        {
            _busy = true;
            _isSuccess = false;
            _status = label;
            _statusDetail = "working…";
            RenderLayered();
            ThreadPool.QueueUserWorkItem(_ =>
            {
                int code = -1;
                string so = "", err = "";
                try
                {
                    ProcessStartInfo psi = new ProcessStartInfo(PeelPaths.CliPath, args);
                    psi.UseShellExecute = false;
                    psi.CreateNoWindow = true;
                    psi.RedirectStandardOutput = true;
                    psi.RedirectStandardError = true;
                    using (Process p = Process.Start(psi))
                    {
                        _currentProc = p;
                        so = p.StandardOutput.ReadToEnd();
                        err = p.StandardError.ReadToEnd();
                        p.WaitForExit();
                        code = p.ExitCode;
                    }
                }
                catch (Exception ex) { err = ex.Message; }
                finally { _currentProc = null; }

                BeginInvoke((MethodInvoker)delegate
                {
                    _busy = false;
                    _lastOutputDir = outDir;
                    if (code == 0)
                    {
                        _isSuccess = true;
                        _status = "Done";
                        _statusDetail = showOutputAndCopy ? "copied text" : "click Open folder";
                        if (showOutputAndCopy && !string.IsNullOrWhiteSpace(so))
                        {
                            try { Clipboard.SetText(so.Trim()); } catch { }
                            MessageBox.Show("QR code copied to clipboard:\n\n" + so.Trim(), "Peel — QR Scanner", MessageBoxButtons.OK, MessageBoxIcon.Information);
                        }
                    }
                    else
                    {
                        _isSuccess = false;
                        _status = "Error";
                        _statusDetail = "see message";
                        MessageBox.Show("Peel couldn't complete that action:\n\n" + (string.IsNullOrWhiteSpace(err) ? so : err).Trim(), "Peel", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                    RenderLayered();
                });
            });
        }
    }

    class TutorialForm : Form
    {
        private readonly string[][] _steps = new string[][] {
            new[] { "STEP 1 OF 5 · PRIVATE & OFFLINE", "Meet Peel — Zero Uploads", "Peel lives quietly in your Windows system tray (bottom-right taskbar near the clock) and converts every file right on your PC.\n\nNo websites. No uploads. Originals are never overwritten.", "Look for the orange Peel icon near your clock." },
            new[] { "STEP 2 OF 5 · HOW TO OPEN", "Select a File & Press Ctrl + Alt + Space", "• Click any file in File Explorer and press Ctrl + Alt + Space — the wheel pops open right at your cursor with that file loaded.\n• Drag the wheel anywhere by its header or outer rim.\n• Or drag files straight onto the Desktop Peel shortcut.", "Windows 11 right-click: Show more options → Send to → Peel." },
            new[] { "STEP 3 OF 5 · CONVERT & TOOLS", "Only Formats That Actually Work", "Peel automatically shows only verified tools for the file you selected:\n• Images: JPG, PNG, WebP, TIFF, BMP, GIF, Shrink 50%, Clean\n• Video: MP4, H.265, AV1, WebM, MOV, GIF, MP3, Mute, Snap, Shrink\n• Audio: MP3, M4A, WAV, FLAC, Opus, OGG, Normalize, Waveform", "Click 'Open folder' right on the wheel when done." },
            new[] { "STEP 4 OF 5 · SYSTEM TRAY", "Always Ready, Zero Clutter", "Click Hide (or press Esc) to tuck Peel away. Right-click the Peel tray icon anytime to reopen the wheel, replay this guide, or shut Peel down completely.", "Use peel.exe in PowerShell for batch automation." },
            new[] { "STEP 5 OF 5 · YOU'RE READY", "Try It Right Now", "Click Get Started below to open the Peel wheel, then drag any photo or video onto it — or select a file in File Explorer and press Ctrl + Alt + Space.", "Free & MIT open source · Built by Debajyoti Adhikari" }
        };

        private int _idx = 0;
        private Label _badge, _title, _body, _tip;
        private Button _back, _next, _shut;
        private readonly Action _onDone;
        private readonly Action _onShutDown;

        public TutorialForm(Action onDone, Action onShutDown)
        {
            _onDone = onDone;
            _onShutDown = onShutDown;

            Text = "Welcome to Peel";
            Size = new Size(560, 420);
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.None;
            BackColor = Color.FromArgb(24, 26, 33);
            ForeColor = Color.White;

            MouseDown += (s, e) => { if (e.Button == MouseButtons.Left) { Native.ReleaseCapture(); Native.SendMessage(Handle, Native.WM_NCLBUTTONDOWN, Native.HTCAPTION, 0); } };

            _badge = new Label { Left = 34, Top = 36, Width = 492, Height = 22, ForeColor = Color.FromArgb(255, 94, 26), Font = new Font("Segoe UI", 9.5f, FontStyle.Bold), TextAlign = ContentAlignment.MiddleCenter };
            _title = new Label { Left = 34, Top = 64, Width = 492, Height = 40, Font = new Font("Segoe UI", 18.5f, FontStyle.Bold), TextAlign = ContentAlignment.MiddleCenter };
            _body = new Label { Left = 44, Top = 120, Width = 472, Height = 148, Font = new Font("Segoe UI", 10.6f), ForeColor = Color.FromArgb(228, 231, 238) };
            _tip = new Label { Left = 44, Top = 276, Width = 472, Height = 28, Font = new Font("Segoe UI", 9.2f, FontStyle.Italic), ForeColor = Color.FromArgb(164, 170, 184), TextAlign = ContentAlignment.MiddleCenter };

            _back = new Button { Text = "Back", Left = 44, Top = 334, Width = 92, Height = 38, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(44, 47, 56), ForeColor = Color.White, Cursor = Cursors.Hand };
            _shut = new Button { Text = "Shut Down", Left = 148, Top = 334, Width = 104, Height = 38, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(84, 30, 34), ForeColor = Color.FromArgb(255, 165, 165), Cursor = Cursors.Hand };
            _next = new Button { Text = "Next", Left = 386, Top = 334, Width = 130, Height = 38, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(255, 94, 26), ForeColor = Color.White, Font = new Font("Segoe UI", 9.5f, FontStyle.Bold), Cursor = Cursors.Hand };
            _back.FlatAppearance.BorderSize = 0;
            _shut.FlatAppearance.BorderSize = 0;
            _next.FlatAppearance.BorderSize = 0;

            _back.Click += (s, e) => { if (_idx > 0) { _idx--; Render(); } };
            _shut.Click += (s, e) => { if (_onShutDown != null) _onShutDown(); };
            _next.Click += (s, e) => {
                if (_idx < _steps.Length - 1) { _idx++; Render(); }
                else { PeelPaths.MarkTutorialSeen(); Hide(); if (_onDone != null) _onDone(); }
            };

            Controls.AddRange(new Control[] { _badge, _title, _body, _tip, _back, _shut, _next });
            Render();
        }

        public void ShowFromStart()
        {
            _idx = 0;
            Render();
            Show();
            BringToFront();
            Activate();
        }

        private void Render()
        {
            string[] s = _steps[_idx];
            _badge.Text = s[0];
            _title.Text = s[1];
            _body.Text = s[2];
            _tip.Text = s[3];
            _back.Enabled = (_idx > 0);
            _next.Text = (_idx == _steps.Length - 1) ? "Get Started" : "Next";
        }
    }

    class PeelContext : ApplicationContext
    {
        private readonly NotifyIcon _tray;
        private readonly WheelForm _wheel;
        private readonly TutorialForm _tutorial;
        private readonly HotkeyWindow _hotkeyWin;

        public PeelContext(string[] args)
        {
            Icon appIcon = Native.CreatePeelIcon();
            _wheel = new WheelForm(ShowTutorial, ShutDown);
            _wheel.Icon = appIcon;

            _tutorial = new TutorialForm(() => _wheel.SummonAtCursor(), ShutDown);
            _tutorial.Icon = appIcon;

            ContextMenu menu = new ContextMenu();
            menu.MenuItems.Add("Open Drop Wheel (Ctrl+Alt+Space)", (s, e) => {
                string[] sel = Native.GetSelectedExplorerFiles();
                if (sel.Length > 0) _wheel.SetFiles(sel);
                _wheel.SummonAtCursor();
            });
            menu.MenuItems.Add("How to Use Peel (Tutorial)…", (s, e) => ShowTutorial());
            menu.MenuItems.Add("Open Install Folder", (s, e) => { try { Process.Start("explorer.exe", PeelPaths.AppDir); } catch { } });
            menu.MenuItems.Add("-");
            menu.MenuItems.Add("Shut Down Peel", (s, e) => ShutDown());

            _tray = new NotifyIcon
            {
                Icon = appIcon,
                Text = "Peel — Offline File Converter (Ctrl+Alt+Space)",
                ContextMenu = menu,
                Visible = true
            };
            _tray.DoubleClick += (s, e) => _wheel.SummonAtCursor();

            _hotkeyWin = new HotkeyWindow(() =>
            {
                if (_wheel.Visible)
                {
                    _wheel.Hide();
                }
                else
                {
                    string[] sel = Native.GetSelectedExplorerFiles();
                    if (sel.Length > 0) _wheel.SetFiles(sel);
                    _wheel.SummonAtCursor();
                }
            });

            if (args != null && args.Length > 0)
            {
                _wheel.SetFiles(args);
                _wheel.SummonAtCursor();
            }
            else if (!PeelPaths.HasSeenTutorial())
            {
                _tutorial.ShowFromStart();
            }
            else
            {
                _tray.ShowBalloonTip(2200, "Peel is ready", "Select a file and press Ctrl + Alt + Space.", ToolTipIcon.Info);
            }
        }

        private void ShowTutorial()
        {
            _wheel.Hide();
            _tutorial.ShowFromStart();
        }

        private void ShutDown()
        {
            _wheel.CancelRunning();
            _hotkeyWin.Dispose();
            _tray.Visible = false;
            _tray.Dispose();
            _wheel.Close();
            _tutorial.Close();
            ExitThread();
        }
    }

    class HotkeyWindow : NativeWindow, IDisposable
    {
        private readonly Action _onHotkey;
        public HotkeyWindow(Action onHotkey)
        {
            _onHotkey = onHotkey;
            CreateHandle(new CreateParams());
            Native.RegisterHotKey(Handle, Native.HOTKEY_ID, Native.MOD_CONTROL | Native.MOD_ALT | Native.MOD_NOREPEAT, Native.VK_SPACE);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == Native.WM_HOTKEY && m.WParam.ToInt32() == Native.HOTKEY_ID)
            {
                if (_onHotkey != null) _onHotkey();
                return;
            }
            base.WndProc(ref m);
        }

        public void Dispose()
        {
            try { Native.UnregisterHotKey(Handle, Native.HOTKEY_ID); } catch { }
            DestroyHandle();
        }
    }

    static class Program
    {
        [STAThread]
        static void Main(string[] args)
        {
            Native.SetProcessDPIAware();
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new PeelContext(args));
        }
    }
}
