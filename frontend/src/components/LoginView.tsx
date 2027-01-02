import { useState, type FormEvent } from 'react';
import { Lock } from 'lucide-react';
import { api } from '../api';
import { useI18n } from '../i18n';

interface LoginViewProps {
  onSuccess: () => void;
}

export function LoginView({ onSuccess }: LoginViewProps) {
  const { lang, setLang, t } = useI18n();
  const [password, setPassword] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    if (!password || submitting) return;
    setSubmitting(true);
    setErrorMsg(null);
    try {
      const res = await api.login(password);
      if (res.ok) {
        setPassword('');
        onSuccess();
      } else if (res.status === 429) {
        setErrorMsg(t.tooManyAttempts);
      } else if (res.status === 401) {
        setErrorMsg(t.invalidPassword);
      } else {
        setErrorMsg(`${t.httpErrorPrefix} ${res.status}`);
      }
    } catch {
      setErrorMsg(t.connError);
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div className="login-shell">
      <form className="panel login-card" onSubmit={handleSubmit}>
        <div className="login-header">
          <div className="brand">
            <div className="brand-icon" aria-hidden="true">
              <svg viewBox="0 0 32 32" width="28" height="28">
                <circle cx="16" cy="16" r="11" fill="none" stroke="rgba(148,163,184,0.24)" strokeWidth="1" />
                <circle cx="16" cy="16" r="5.5" fill="none" stroke="rgba(148,163,184,0.16)" strokeWidth="0.9" />
                <g>
                  <line x1="16" y1="16" x2="23.8" y2="16" stroke="#f59e0b" strokeWidth="2.1" strokeLinecap="round" />
                  <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#f59e0b" />
                </g>
                <g transform="rotate(120 16 16)">
                  <line x1="16" y1="16" x2="23.8" y2="16" stroke="#38bdf8" strokeWidth="2.1" strokeLinecap="round" />
                  <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#38bdf8" />
                </g>
                <g transform="rotate(-120 16 16)">
                  <line x1="16" y1="16" x2="23.8" y2="16" stroke="#a78bfa" strokeWidth="2.1" strokeLinecap="round" />
                  <polygon points="27.2,16 22.8,13.6 22.8,18.4" fill="#a78bfa" />
                </g>
                <circle cx="16" cy="16" r="1.9" fill="#f1f5f9" />
              </svg>
            </div>
            <div>
              <h1>{t.loginTitle}</h1>
            </div>
          </div>

          <div className="seg" role="group" aria-label="Language">
            <button
              type="button"
              className={`seg-btn ${lang === 'de' ? 'active' : ''}`}
              onClick={() => setLang('de')}
            >
              DE
            </button>
            <button
              type="button"
              className={`seg-btn ${lang === 'en' ? 'active' : ''}`}
              onClick={() => setLang('en')}
            >
              EN
            </button>
          </div>
        </div>

        <p className="login-subtitle">{t.loginSubtitle}</p>

        <label className="login-label" htmlFor="km-password">
          <Lock size={14} />
          <span>{t.passwordLabel}</span>
        </label>
        <input
          id="km-password"
          type="password"
          className="login-input"
          autoComplete="current-password"
          autoFocus
          placeholder={t.passwordPlaceholder}
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />

        {errorMsg && (
          <div className="login-error" role="alert">
            {errorMsg}
          </div>
        )}

        <button
          type="submit"
          className="btn login-submit"
          disabled={submitting || !password}
        >
          {submitting ? t.loggingIn : t.loginButton}
        </button>
      </form>
    </div>
  );
}
