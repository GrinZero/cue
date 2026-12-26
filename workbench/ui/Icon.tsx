import { Canvas, token } from "nsh";

export type IconName =
  | "activity"
  | "alert"
  | "bluetooth"
  | "check"
  | "command"
  | "cpu"
  | "eye"
  | "eyeOff"
  | "lock"
  | "mic"
  | "moon"
  | "mouse"
  | "play"
  | "plus"
  | "refresh"
  | "settings"
  | "shield"
  | "sliders"
  | "sparkles"
  | "sun"
  | "trash"
  | "zap";

export type IconTone =
  | "foreground"
  | "muted"
  | "primaryFg"
  | "verified"
  | "warning"
  | "destructive"
  | "signal"
  | "neural"
  | "activePadFg";

const TONE_MAP: Record<IconTone, string> = {
  foreground: "foreground",
  muted: "muted-foreground",
  primaryFg: "primary-foreground",
  verified: "verified",
  warning: "warning",
  destructive: "destructive",
  signal: "signal",
  neural: "neural",
  activePadFg: "hardware-pad-active-fg",
};

/** App-owned vector icon drawn on NSH Canvas using semantic theme tokens. */
export function UiIcon(props: {
  name: IconName;
  size?: number;
  tone?: IconTone;
  strokeWidth?: number;
}) {
  const px = () => props.size ?? 15;
  return (
    <Canvas
      style={{ width: px(), height: px(), flexShrink: 0, pointerEvents: "none" }}
      accessibilityElementsHidden={true}
      draw={(cx, size) => {
        const w = size.width || px();
        const h = size.height || px();
        cx.clearRect(0, 0, w, h);
        cx.save();
        cx.scale(w / 24, h / 24);
        const col = token(TONE_MAP[props.tone ?? "foreground"] as "foreground");
        cx.strokeStyle = col;
        cx.fillStyle = col;
        cx.lineWidth = props.strokeWidth ?? 1.9;
        cx.lineCap = "round";
        cx.lineJoin = "round";

        switch (props.name) {
          case "activity":
            cx.beginPath();
            cx.moveTo(2.5, 12);
            cx.lineTo(6.5, 12);
            cx.lineTo(9.5, 4.5);
            cx.lineTo(14.5, 19.5);
            cx.lineTo(17.5, 12);
            cx.lineTo(21.5, 12);
            cx.stroke();
            break;
          case "alert":
            cx.beginPath();
            cx.moveTo(12, 3.5);
            cx.lineTo(21, 19.5);
            cx.lineTo(3, 19.5);
            cx.closePath();
            cx.stroke();
            cx.beginPath();
            cx.moveTo(12, 9.5);
            cx.lineTo(12, 13.8);
            cx.stroke();
            cx.beginPath();
            cx.arc(12, 16.8, 1.0, 0, Math.PI * 2);
            cx.fill();
            break;
          case "bluetooth":
            cx.beginPath();
            cx.moveTo(7, 7);
            cx.lineTo(17, 17);
            cx.lineTo(12, 21.5);
            cx.lineTo(12, 2.5);
            cx.lineTo(17, 7);
            cx.lineTo(7, 17);
            cx.stroke();
            break;
          case "check":
            cx.beginPath();
            cx.moveTo(5, 12.5);
            cx.lineTo(10, 17.5);
            cx.lineTo(19, 7);
            cx.stroke();
            break;
          case "command":
            cx.beginPath();
            cx.rect(9, 9, 6, 6);
            cx.stroke();
            for (const [x, y] of [[6.5, 6.5], [17.5, 6.5], [6.5, 17.5], [17.5, 17.5]]) {
              cx.beginPath();
              cx.arc(x, y, 2.5, 0, Math.PI * 2);
              cx.stroke();
            }
            break;
          case "cpu":
            cx.beginPath();
            cx.roundRect(6, 6, 12, 12, 2);
            cx.stroke();
            cx.beginPath();
            cx.rect(9.5, 9.5, 5, 5);
            cx.stroke();
            for (const p of [9, 15]) {
              cx.beginPath();
              cx.moveTo(p, 2.5); cx.lineTo(p, 6);
              cx.moveTo(p, 18); cx.lineTo(p, 21.5);
              cx.moveTo(2.5, p); cx.lineTo(6, p);
              cx.moveTo(18, p); cx.lineTo(21.5, p);
              cx.stroke();
            }
            break;
          case "eye":
            cx.beginPath();
            cx.moveTo(2.5, 12);
            cx.quadraticCurveTo(12, 4.5, 21.5, 12);
            cx.quadraticCurveTo(12, 19.5, 2.5, 12);
            cx.stroke();
            cx.beginPath();
            cx.arc(12, 12, 3, 0, Math.PI * 2);
            cx.stroke();
            break;
          case "eyeOff":
            cx.beginPath();
            cx.moveTo(3, 3);
            cx.lineTo(21, 21);
            cx.stroke();
            cx.beginPath();
            cx.moveTo(5.5, 9.5);
            cx.quadraticCurveTo(12, 5.5, 20.5, 12);
            cx.stroke();
            cx.beginPath();
            cx.moveTo(3.5, 12);
            cx.quadraticCurveTo(10, 18, 17, 15.5);
            cx.stroke();
            break;
          case "lock":
            cx.beginPath();
            cx.roundRect(5, 11, 14, 10, 2);
            cx.stroke();
            cx.beginPath();
            cx.arc(12, 11, 4, Math.PI, 0);
            cx.stroke();
            break;
          case "mic":
            cx.beginPath();
            cx.roundRect(9, 3, 6, 10, 3);
            cx.stroke();
            cx.beginPath();
            cx.arc(12, 11.5, 6, 0, Math.PI);
            cx.stroke();
            cx.beginPath();
            cx.moveTo(12, 17.5);
            cx.lineTo(12, 21);
            cx.moveTo(8.5, 21);
            cx.lineTo(15.5, 21);
            cx.stroke();
            break;
          case "moon":
            cx.beginPath();
            cx.arc(13, 12, 7.5, 0.55, Math.PI * 1.65);
            cx.quadraticCurveTo(10.5, 12.5, 19, 16);
            cx.stroke();
            break;
          case "mouse":
            cx.beginPath();
            cx.roundRect(6, 3, 12, 18, 6);
            cx.stroke();
            cx.beginPath();
            cx.moveTo(12, 7);
            cx.lineTo(12, 11);
            cx.stroke();
            break;
          case "play":
            cx.beginPath();
            cx.moveTo(6.5, 4.5);
            cx.lineTo(19.5, 12);
            cx.lineTo(6.5, 19.5);
            cx.closePath();
            cx.stroke();
            break;
          case "plus":
            cx.beginPath();
            cx.moveTo(12, 5); cx.lineTo(12, 19);
            cx.moveTo(5, 12); cx.lineTo(19, 12);
            cx.stroke();
            break;
          case "refresh":
            cx.beginPath();
            cx.arc(12, 12, 7.5, 0.4, Math.PI * 1.85);
            cx.stroke();
            cx.beginPath();
            cx.moveTo(16, 4.5);
            cx.lineTo(19.5, 6);
            cx.lineTo(18, 9.5);
            cx.stroke();
            break;
          case "settings":
            cx.beginPath();
            cx.arc(12, 12, 3.2, 0, Math.PI * 2);
            cx.stroke();
            cx.beginPath();
            cx.arc(12, 12, 7.5, 0, Math.PI * 2);
            cx.stroke();
            break;
          case "shield":
            cx.beginPath();
            cx.moveTo(12, 3);
            cx.lineTo(19.5, 6.2);
            cx.lineTo(19.5, 12.2);
            cx.quadraticCurveTo(19.5, 17.8, 12, 21);
            cx.quadraticCurveTo(4.5, 17.8, 4.5, 12.2);
            cx.lineTo(4.5, 6.2);
            cx.closePath();
            cx.stroke();
            break;
          case "sliders":
            cx.beginPath();
            cx.moveTo(4, 7); cx.lineTo(20, 7);
            cx.moveTo(4, 12); cx.lineTo(20, 12);
            cx.moveTo(4, 17); cx.lineTo(20, 17);
            cx.stroke();
            cx.beginPath(); cx.arc(9, 7, 2.1, 0, Math.PI * 2); cx.fill();
            cx.beginPath(); cx.arc(15.5, 12, 2.1, 0, Math.PI * 2); cx.fill();
            cx.beginPath(); cx.arc(10.5, 17, 2.1, 0, Math.PI * 2); cx.fill();
            break;
          case "sparkles":
            cx.beginPath();
            cx.moveTo(12, 3);
            cx.quadraticCurveTo(12, 12, 21, 12);
            cx.quadraticCurveTo(12, 12, 12, 21);
            cx.quadraticCurveTo(12, 12, 3, 12);
            cx.quadraticCurveTo(12, 12, 12, 3);
            cx.stroke();
            break;
          case "sun":
            cx.beginPath();
            cx.arc(12, 12, 4.2, 0, Math.PI * 2);
            cx.stroke();
            for (let i = 0; i < 8; i++) {
              const a = (i * Math.PI) / 4;
              cx.beginPath();
              cx.moveTo(12 + Math.cos(a) * 6.8, 12 + Math.sin(a) * 6.8);
              cx.lineTo(12 + Math.cos(a) * 9.5, 12 + Math.sin(a) * 9.5);
              cx.stroke();
            }
            break;
          case "trash":
            cx.beginPath();
            cx.moveTo(4.5, 6.5); cx.lineTo(19.5, 6.5);
            cx.moveTo(9, 6.5); cx.lineTo(9.5, 4); cx.lineTo(14.5, 4); cx.lineTo(15, 6.5);
            cx.moveTo(6.5, 6.5); cx.lineTo(7.5, 19.5); cx.lineTo(16.5, 19.5); cx.lineTo(17.5, 6.5);
            cx.stroke();
            break;
          case "zap":
            cx.beginPath();
            cx.moveTo(13.2, 2.5);
            cx.lineTo(5, 13.2);
            cx.lineTo(11.5, 13.2);
            cx.lineTo(10.8, 21.5);
            cx.lineTo(19, 10.8);
            cx.lineTo(12.5, 10.8);
            cx.closePath();
            cx.stroke();
            break;
        }
        cx.restore();
      }}
    />
  );
}
