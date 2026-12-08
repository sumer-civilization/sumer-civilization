import { useEffect, useRef, useState } from 'react';

interface Props {
  open: boolean;
  onClose: () => void;
  onExecute: (cmd: string) => Promise<void>;
}

const SUGGESTIONS = [
  { cmd: '/upgrade ziggurat', hint: 'Upgrade the Great Ziggurat' },
  { cmd: '/upgrade barley_terraces', hint: 'Expand Irrigated Barley Terraces' },
  { cmd: '/train phalanx 5', hint: 'Train 5 Bronze Phalanx Spearmen' },
  { cmd: '/barge dilmun 100', hint: 'Dispatch 100 Silver trade barge to Dilmun (Copper)' },
  { cmd: '/barge elam 100', hint: 'Dispatch 100 Silver trade barge to Elam (Tin)' },
  { cmd: '/fallow', hint: 'Switch terraces to Fallow Flush (drain salinity)' },
  { cmd: '/intensive', hint: 'Switch terraces to Intensive Barley farming' },
  { cmd: '/checkin', hint: 'Sit on the Throne & renew 7-day MCP lease' },
  { cmd: '/map', hint: 'Switch to Two-Rivers Basin Map' },
  { cmd: '/throne', hint: 'Open Throne Room & MCP Sukkal Sanctum' },
];

export function CommandPalette({ open, onClose, onExecute }: Props) {
  const [input, setInput] = useState('/');
  const inputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    if (open) {
      setInput('/');
      setTimeout(() => inputRef.current?.focus(), 10);
    }
  }, [open]);

  if (!open) return null;

  const filtered = SUGGESTIONS.filter(
    (s) => s.cmd.includes(input.toLowerCase()) || s.hint.toLowerCase().includes(input.toLowerCase())
  );

  const run = async (cmd: string) => {
    await onExecute(cmd);
    onClose();
  };

  return (
    <div className="palette-backdrop" onClick={onClose}>
      <div className="palette-modal" onClick={(e) => e.stopPropagation()}>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            if (input.trim()) void run(input.trim());
          }}
        >
          <input
            ref={inputRef}
            value={input}
            onChange={(e) => setInput(e.target.value)}
            placeholder="Type a royal decree (/upgrade ziggurat, /barge dilmun 100, /fallow)..."
          />
        </form>
        <div className="palette-list">
          {filtered.map((item) => (
            <button key={item.cmd} type="button" onClick={() => void run(item.cmd)}>
              <strong>{item.cmd}</strong>
              <span>{item.hint}</span>
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}
