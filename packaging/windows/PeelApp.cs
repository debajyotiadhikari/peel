using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

namespace PeelWindows
{
    static class Native
    {
        public const int WM_HOTKEY = 0x0312;
        public const int MOD_ALT = 0x0001;
        public const int MOD_CONTROL = 0x0002;
        public const int MOD_NOREPEAT = 0x4000;
        public const int VK_SPACE = 0x20;
        public const int HOTKEY_ID = 0x5045;

        [DllImport("user32.dll")]
        public static extern bool RegisterHotKey(IntPtr hWnd, int id, int fsModifiers, int vk);

        [DllImport("user32.dll")]
        public static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll")]
        public static extern bool SetForegroundWindow(IntPtr hWnd);

        [DllImport("user32.dll")]
        public static extern bool SetProcessDPIAware();

        public static Icon CreatePeelIcon()
        {
            using (Bitmap bmp = new Bitmap(64, 64))
            using (Graphics g = Graphics.FromImage(bmp))
            {
                g.SmoothingMode = SmoothingMode.AntiAlias;
                g.Clear(Color.Transparent);
                using (GraphicsPath bg = RoundedRect(new Rectangle(2, 2, 60, 60), 15))
                using (SolidBrush br = new SolidBrush(Color.FromArgb(24, 25, 30)))
                using (Pen border = new Pen(Color.FromArgb(90, 255, 255, 255), 1.5f))
                {
                    g.FillPath(br, bg);
                    g.DrawPath(border, bg);
                }
                // 5 wheel petals with 1 bright Peel Orange petal
                RectangleF ring = new RectangleF(13, 13, 38, 38);
                for (int i = 0; i < 5; i++)
                {
                    float start = -90f + i * 72f + 4f;
                    Color c = (i == 0) ? Color.FromArgb(255, 94, 26) : Color.FromArgb(95, 100, 114);
                    using (Pen p = new Pen(c, 9.5f))
                    {
                        g.DrawArc(p, ring, start, 64f);
                    }
                }
                return Icon.FromHandle(bmp.GetHicon());
            }
        }

        public static GraphicsPath RoundedRect(Rectangle bounds, int radius)
        {
            int d = radius * 2;
            GraphicsPath path = new GraphicsPath();
            path.AddArc(bounds.X, bounds.Y, d, d, 180, 90);
            path.AddArc(bounds.Right - d, bounds.Y, d, d, 270, 90);
            path.AddArc(bounds.Right - d, bounds.Bottom - d, d, d, 0, 90);
            path.AddArc(bounds.X, bounds.Bottom - d, d, d, 90, 90);
            path.CloseFigure();
            return path;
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
        public static string SeenFile { get { return Path.Combine(StateDir, "tutorial_seen.flag"); } }
        public static bool HasSeenTutorial() { return File.Exists(SeenFile); }
        public static void MarkTutorialSeen() { try { File.WriteAllText(SeenFile, "1"); } catch { } }
    }

    class PetalAction
    {
        public string Label;
        public string Sub;
        public string Kind; // convert, shrink, mute, clean
        public string Arg;
        public PetalAction(string label, string sub, string kind, string arg)
        {
            Label = label; Sub = sub; Kind = kind; Arg = arg;
        }
    }

    class WheelForm : Form
    {
        private List<string> _files = new List<string>();
        private List<PetalAction> _actions = new List<PetalAction>();
        private int _hoverIndex = -1;
        private int _mode = 0; // 0=Convert, 1=Tools
        private bool _busy = false;
        private string _status = "Drop files here or click Browse";
        private string _lastOutputDir = null;
        private Process _currentProc = null;
        private readonly Color _orange = Color.FromArgb(255, 94, 26);
        private readonly Action _onTutorial;
        private readonly Action _onShutDown;

        private Rectangle _btnConvertRect = new Rectangle(110, 412, 88, 28);
        private Rectangle _btnToolsRect = new Rectangle(206, 412, 76, 28);
        private Rectangle _btnBrowseRect = new Rectangle(162, 188, 136, 84);
        private Rectangle _btnGuideRect = new Rectangle(18, 14, 68, 26);
        private Rectangle _btnCloseRect = new Rectangle(374, 14, 68, 26);
        private Rectangle _btnShutRect = new Rectangle(346, 412, 96, 28);

        public WheelForm(Action onTutorial, Action onShutDown)
        {
            _onTutorial = onTutorial;
            _onShutDown = onShutDown;

            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.Manual;
            Size = new Size(460, 456);
            TopMost = true;
            ShowInTaskbar = false;
            DoubleBuffered = true;
            AllowDrop = true;
            KeyPreview = true;
            BackColor = Color.FromArgb(24, 25, 31);
            Region = Region.FromHrgn(CreateRoundRectRgn(0, 0, Width, Height, 28, 28));

            DragEnter += OnDragEnterHandler;
            DragDrop += OnDragDropHandler;
            MouseMove += OnMouseMoveHandler;
            MouseDown += OnMouseDownHandler;
            KeyDown += OnKeyDownHandler;
            RebuildActions();
        }

        [DllImport("gdi32.dll")]
        private static extern IntPtr CreateRoundRectRgn(int nLeft, int nTop, int nRight, int nBottom, int nWidthEllipse, int nHeightEllipse);

        public void SetFiles(IEnumerable<string> files)
        {
            _files.Clear();
            foreach (string f in files)
            {
                if (File.Exists(f) || Directory.Exists(f)) _files.Add(f);
            }
            if (_files.Count == 1)
                _status = Path.GetFileName(_files[0]);
            else if (_files.Count > 1)
                _status = _files.Count + " files selected";
            else
                _status = "Drop files here or click center";
            RebuildActions();
            Invalidate();
        }

        public void SummonAtCursor()
        {
            Point pt = Cursor.Position;
            Rectangle wa = Screen.FromPoint(pt).WorkingArea;
            int x = Math.Max(wa.Left + 12, Math.Min(wa.Right - Width - 12, pt.X - Width / 2));
            int y = Math.Max(wa.Top + 12, Math.Min(wa.Bottom - Height - 12, pt.Y - Height / 2));
            Location = new Point(x, y);
            Show();
            BringToFront();
            Native.SetForegroundWindow(Handle);
            Focus();
            Invalidate();
        }

        public void CancelRunning()
        {
            try { if (_currentProc != null && !_currentProc.HasExited) _currentProc.Kill(); } catch { }
        }

        private void RebuildActions()
        {
            _actions.Clear();
            string ext = (_files.Count > 0) ? Path.GetExtension(_files[0]).ToLowerInvariant().TrimStart('.') : "";

            if (_mode == 1)
            {
                _actions.Add(new PetalAction("SHRINK 50%", "smaller copy", "shrink", "50%"));
                _actions.Add(new PetalAction("10 MB", "target size", "shrink", "10MB"));
                _actions.Add(new PetalAction("2 MB", "target size", "shrink", "2MB"));
                _actions.Add(new PetalAction("MUTE", "strip audio", "mute", ""));
                _actions.Add(new PetalAction("CLEAN", "strip metadata", "clean", ""));
                _actions.Add(new PetalAction("ZIP", "pack archive", "convert", "zip"));
                return;
            }

            if (ext == "mp4" || ext == "mov" || ext == "mkv" || ext == "avi" || ext == "wmv" || ext == "webm" || ext == "m4v")
            {
                _actions.Add(new PetalAction("MP4", "H.264", "convert", "mp4"));
                _actions.Add(new PetalAction("H.265", "smaller", "convert", "h265"));
                _actions.Add(new PetalAction("AV1", "smallest", "convert", "av1"));
                _actions.Add(new PetalAction("WEBM", "VP9 web", "convert", "webm"));
                _actions.Add(new PetalAction("MOV", "QuickTime", "convert", "mov"));
                _actions.Add(new PetalAction("GIF", "loop clip", "convert", "gif"));
                _actions.Add(new PetalAction("MP3", "audio", "convert", "mp3"));
            }
            else if (ext == "mp3" || ext == "m4a" || ext == "wav" || ext == "flac" || ext == "ogg" || ext == "opus" || ext == "aiff")
            {
                _actions.Add(new PetalAction("MP3", "universal", "convert", "mp3"));
                _actions.Add(new PetalAction("M4A", "AAC", "convert", "m4a"));
                _actions.Add(new PetalAction("WAV", "uncompressed", "convert", "wav"));
                _actions.Add(new PetalAction("FLAC", "lossless", "convert", "flac"));
                _actions.Add(new PetalAction("OPUS", "compact", "convert", "opus"));
                _actions.Add(new PetalAction("OGG", "open web", "convert", "ogg"));
            }
            else if (ext == "srt" || ext == "vtt")
            {
                _actions.Add(new PetalAction("SRT", "subtitles", "convert", "srt"));
                _actions.Add(new PetalAction("VTT", "web captions", "convert", "vtt"));
                _actions.Add(new PetalAction("TXT", "plain text", "convert", "txt"));
                _actions.Add(new PetalAction("ZIP", "archive", "convert", "zip"));
            }
            else
            {
                _actions.Add(new PetalAction("JPG", "universal", "convert", "jpg"));
                _actions.Add(new PetalAction("PNG", "lossless", "convert", "png"));
                _actions.Add(new PetalAction("WEBP", "smaller web", "convert", "webp"));
                _actions.Add(new PetalAction("TIFF", "archival", "convert", "tiff"));
                _actions.Add(new PetalAction("GIF", "graphic", "convert", "gif"));
                _actions.Add(new PetalAction("PDF", "document", "convert", "pdf"));
                _actions.Add(new PetalAction("ZIP", "archive", "convert", "zip"));
            }
        }

        private int HitTestPetal(Point pt)
        {
            float cx = 230f, cy = 228f;
            float dx = pt.X - cx, dy = pt.Y - cy;
            double dist = Math.Sqrt(dx * dx + dy * dy);
            if (dist < 68 || dist > 158) return -1;
            double ang = (Math.Atan2(dy, dx) * 180.0 / Math.PI) + 90.0;
            if (ang < 0) ang += 360.0;
            float step = 360f / _actions.Count;
            double shifted = (ang + step / 2.0) % 360.0;
            return Math.Min(_actions.Count - 1, (int)(shifted / step));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;

            // Subtle outer rim
            using (Pen rim = new Pen(Color.FromArgb(48, 255, 255, 255), 1.5f))
            using (GraphicsPath border = Native.RoundedRect(new Rectangle(1, 1, Width - 3, Height - 3), 27))
                g.DrawPath(rim, border);

            // Header bar buttons
            DrawChip(g, _btnGuideRect, "Guide", false, Color.FromArgb(44, 46, 54), Color.FromArgb(225, 227, 232));
            DrawChip(g, _btnCloseRect, "Hide", false, Color.FromArgb(44, 46, 54), Color.FromArgb(190, 193, 202));

            using (Font hf = new Font("Segoe UI", 9.5f, FontStyle.Bold))
            using (SolidBrush hb = new SolidBrush(Color.FromArgb(170, 174, 184)))
            {
                SizeF sz = g.MeasureString("PEEL · CTRL + ALT + SPACE", hf);
                g.DrawString("PEEL · CTRL + ALT + SPACE", hf, hb, (Width - sz.Width) / 2f, 18f);
            }

            // Radial petals
            float cx = 230f, cy = 228f, rIn = 68f, rOut = 156f;
            float step = 360f / _actions.Count;
            float gap = 3.5f;

            for (int i = 0; i < _actions.Count; i++)
            {
                float start = -90f - step / 2f + i * step + gap / 2f;
                float sweep = step - gap;
                bool active = (i == _hoverIndex);

                using (GraphicsPath petal = new GraphicsPath())
                {
                    petal.AddArc(cx - rOut, cy - rOut, rOut * 2, rOut * 2, start, sweep);
                    petal.AddArc(cx - rIn, cy - rIn, rIn * 2, rIn * 2, start + sweep, -sweep);
                    petal.CloseFigure();

                    Color fill = active ? _orange : Color.FromArgb(42, 44, 52);
                    Color stroke = active ? Color.FromArgb(255, 168, 120) : Color.FromArgb(40, 255, 255, 255);
                    using (SolidBrush br = new SolidBrush(fill))
                    using (Pen pen = new Pen(stroke, active ? 1.8f : 1f))
                    {
                        g.FillPath(br, petal);
                        g.DrawPath(pen, petal);
                    }
                }

                double mid = (start + sweep / 2f) * Math.PI / 180.0;
                float lx = cx + (float)Math.Cos(mid) * 112f;
                float ly = cy + (float)Math.Sin(mid) * 112f;
                using (Font lf = new Font("Segoe UI", _actions[i].Label.Length > 6 ? 8.8f : 10.5f, FontStyle.Bold))
                using (SolidBrush tb = new SolidBrush(Color.White))
                {
                    SizeF s = g.MeasureString(_actions[i].Label, lf);
                    g.DrawString(_actions[i].Label, lf, tb, lx - s.Width / 2f, ly - s.Height / 2f);
                }
            }

            // Center hub
            using (SolidBrush cb = new SolidBrush(Color.FromArgb(30, 32, 38)))
            using (Pen cp = new Pen(_busy ? _orange : Color.FromArgb(55, 255, 255, 255), 1.5f))
            {
                g.FillEllipse(cb, cx - 60, cy - 60, 120, 120);
                g.DrawEllipse(cp, cx - 60, cy - 60, 120, 120);
            }

            string centerTitle = _busy ? "Working…" : (_hoverIndex >= 0 ? _actions[_hoverIndex].Label : (_files.Count > 0 ? "PICK ONE" : "DROP FILES"));
            string centerSub = _hoverIndex >= 0 ? _actions[_hoverIndex].Sub : (_files.Count > 0 ? ShortName(_status, 18) : "or click here");
            using (Font tf = new Font("Segoe UI", 10.5f, FontStyle.Bold))
            using (Font sf = new Font("Segoe UI", 8.2f, FontStyle.Regular))
            using (SolidBrush tb = new SolidBrush(_hoverIndex >= 0 ? Color.FromArgb(255, 130, 72) : Color.White))
            using (SolidBrush sb = new SolidBrush(Color.FromArgb(180, 184, 194)))
            {
                SizeF ts = g.MeasureString(centerTitle, tf);
                SizeF ss = g.MeasureString(centerSub, sf);
                g.DrawString(centerTitle, tf, tb, cx - ts.Width / 2f, cy - ts.Height + 2);
                g.DrawString(centerSub, sf, sb, cx - ss.Width / 2f, cy + 4);
            }

            // Footer pills: Convert / Tools / Shut Down
            DrawChip(g, _btnConvertRect, "Convert", _mode == 0, _mode == 0 ? _orange : Color.FromArgb(44, 46, 54), Color.White);
            DrawChip(g, _btnToolsRect, "Tools", _mode == 1, _mode == 1 ? _orange : Color.FromArgb(44, 46, 54), Color.White);
            DrawChip(g, _btnShutRect, "Shut Down", false, Color.FromArgb(74, 30, 32), Color.FromArgb(255, 150, 150));

            if (!string.IsNullOrEmpty(_lastOutputDir))
            {
                using (Font f = new Font("Segoe UI", 8.5f, FontStyle.Underline))
                using (SolidBrush b = new SolidBrush(Color.FromArgb(110, 224, 145)))
                {
                    g.DrawString("Open folder", f, b, 18f, 418f);
                }
            }
        }

        private void DrawChip(Graphics g, Rectangle r, string text, bool active, Color bg, Color fg)
        {
            using (GraphicsPath p = Native.RoundedRect(r, r.Height / 2))
            using (SolidBrush b = new SolidBrush(bg))
            using (Font f = new Font("Segoe UI", 9f, FontStyle.Bold))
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

        private void OnDragEnterHandler(object sender, DragEventArgs e)
        {
            if (e.Data.GetDataPresent(DataFormats.FileDrop)) e.Effect = DragDropEffects.Copy;
        }

        private void OnDragDropHandler(object sender, DragEventArgs e)
        {
            string[] dropped = e.Data.GetData(DataFormats.FileDrop) as string[];
            if (dropped != null && dropped.Length > 0) SetFiles(dropped);
        }

        private void OnMouseMoveHandler(object sender, MouseEventArgs e)
        {
            int hit = HitTestPetal(e.Location);
            if (hit != _hoverIndex)
            {
                _hoverIndex = hit;
                Cursor = (hit >= 0 || _btnConvertRect.Contains(e.Location) || _btnToolsRect.Contains(e.Location) || _btnGuideRect.Contains(e.Location) || _btnCloseRect.Contains(e.Location) || _btnShutRect.Contains(e.Location))
                    ? Cursors.Hand : Cursors.Default;
                Invalidate();
            }
        }

        private void OnMouseDownHandler(object sender, MouseEventArgs e)
        {
            if (_btnCloseRect.Contains(e.Location)) { Hide(); return; }
            if (_btnGuideRect.Contains(e.Location)) { if (_onTutorial != null) _onTutorial(); return; }
            if (_btnShutRect.Contains(e.Location)) { if (_onShutDown != null) _onShutDown(); return; }
            if (_btnConvertRect.Contains(e.Location)) { _mode = 0; RebuildActions(); Invalidate(); return; }
            if (_btnToolsRect.Contains(e.Location)) { _mode = 1; RebuildActions(); Invalidate(); return; }
            if (!string.IsNullOrEmpty(_lastOutputDir) && new Rectangle(14, 412, 92, 28).Contains(e.Location))
            {
                try { Process.Start("explorer.exe", "\"" + _lastOutputDir + "\""); } catch { }
                return;
            }
            if (_files.Count == 0 && _btnBrowseRect.Contains(e.Location))
            {
                PickFiles();
                return;
            }
            int hit = HitTestPetal(e.Location);
            if (hit >= 0 && !_busy)
            {
                if (_files.Count == 0) { PickFiles(); return; }
                RunAction(_actions[hit]);
            }
        }

        private void OnKeyDownHandler(object sender, KeyEventArgs e)
        {
            if (e.KeyCode == Keys.Escape) Hide();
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
            _busy = true;
            _status = act.Label + "…";
            Invalidate();

            List<string> filesCopy = new List<string>(_files);
            string firstDir = Path.GetDirectoryName(filesCopy[0]);

            ThreadPool.QueueUserWorkItem(_ =>
            {
                int ok = 0, fail = 0;
                string lastErr = "";
                foreach (string f in filesCopy)
                {
                    string args = "";
                    if (act.Kind == "convert") args = string.Format("convert \"{0}\" --to {1}", f, act.Arg);
                    else if (act.Kind == "shrink") args = string.Format("shrink \"{0}\" --target {1}", f, act.Arg);
                    else if (act.Kind == "mute") args = string.Format("mute \"{0}\"", f);
                    else if (act.Kind == "clean") args = string.Format("clean \"{0}\"", f);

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
                            p.WaitForExit();
                            if (p.ExitCode == 0) ok++;
                            else { fail++; lastErr = err; }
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
                        _status = "✓ Saved " + ok + " file(s)";
                    }
                    else
                    {
                        _status = fail + " failed";
                        MessageBox.Show("Some conversions failed:\n" + lastErr, "Peel", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                    }
                    Invalidate();
                });
            });
        }
    }

    class TutorialForm : Form
    {
        private readonly string[][] _steps = new string[][] {
            new[] { "STEP 1 OF 5 · PRIVATE & OFFLINE", "Meet Peel — Zero Uploads", "Peel lives quietly in your Windows system tray (bottom-right taskbar near the clock) and converts every file right on your PC.\n\nNo websites. No uploads. Your original files are never overwritten by default.", "Look for the orange Peel icon in your taskbar tray." },
            new[] { "STEP 2 OF 5 · HOW TO OPEN", "Open the Wheel in 3 Easy Ways", "• Press Ctrl + Alt + Space anywhere on Windows.\n• Double-click the Peel icon on your Desktop (or drag files onto it).\n• Windows 11 right-click: Show more options → Send to → Peel (or Shift + Right-click).", "Press Esc anytime to hide the wheel." },
            new[] { "STEP 3 OF 5 · CONVERT & SHRINK", "Convert, Shrink & Clean in One Click", "Drop any photo, video, audio, PDF, subtitle, or archive onto the wheel.\n\n• Convert tab — JPG, PNG, WebP, MP4, H.265, AV1, WebM, MP3, FLAC, PDF, ZIP.\n• Tools tab — Shrink 50%, target 10 MB / 2 MB, Mute video, Strip metadata.", "Saved copies always appear right beside your original file." },
            new[] { "STEP 4 OF 5 · SYSTEM TRAY", "Always Ready, Zero Clutter", "Closing the wheel only hides it — Peel stays ready in your system tray using almost zero memory.\n\nRight-click the Peel tray icon anytime to open the wheel, reopen this tutorial, or shut Peel down completely.", "Use the full peel.exe CLI in PowerShell/CMD for automation." },
            new[] { "STEP 5 OF 5 · YOU'RE READY", "Try It Right Now", "Click Get Started below to open the Peel Drop Wheel — then drag any photo or video onto it and click a format petal.\n\nClick Shut Down whenever you want Peel completely off.", "Free & open source (MIT) · Built by Debajyoti Adhikari" }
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
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            BackColor = Color.FromArgb(24, 25, 31);
            ForeColor = Color.White;

            _badge = new Label { Left = 34, Top = 30, Width = 476, Height = 22, ForeColor = Color.FromArgb(255, 94, 26), Font = new Font("Segoe UI", 9.5f, FontStyle.Bold), TextAlign = ContentAlignment.MiddleCenter };
            _title = new Label { Left = 34, Top = 56, Width = 476, Height = 40, Font = new Font("Segoe UI", 19f, FontStyle.Bold), TextAlign = ContentAlignment.MiddleCenter };
            _body = new Label { Left = 42, Top = 112, Width = 460, Height = 154, Font = new Font("Segoe UI", 10.8f), ForeColor = Color.FromArgb(230, 232, 238) };
            _tip = new Label { Left = 42, Top = 274, Width = 460, Height = 30, Font = new Font("Segoe UI", 9.2f, FontStyle.Italic), ForeColor = Color.FromArgb(165, 170, 182), TextAlign = ContentAlignment.MiddleCenter };

            _back = new Button { Text = "Back", Left = 34, Top = 326, Width = 90, Height = 36, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(44, 46, 54), ForeColor = Color.White };
            _shut = new Button { Text = "Shut Down", Left = 136, Top = 326, Width = 104, Height = 36, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(74, 30, 32), ForeColor = Color.FromArgb(255, 150, 150) };
            _next = new Button { Text = "Next", Left = 380, Top = 326, Width = 130, Height = 36, FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(255, 94, 26), ForeColor = Color.White, Font = new Font("Segoe UI", 9.5f, FontStyle.Bold) };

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
            menu.MenuItems.Add("Open Drop Wheel (Ctrl+Alt+Space)", (s, e) => _wheel.SummonAtCursor());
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
                if (_wheel.Visible) _wheel.Hide();
                else _wheel.SummonAtCursor();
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
                _tray.ShowBalloonTip(2600, "Peel is ready", "Press Ctrl + Alt + Space anytime to open the wheel.", ToolTipIcon.Info);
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
