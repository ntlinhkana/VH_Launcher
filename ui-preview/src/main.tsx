import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '../kit/stageshow.css'
import './styles/gekkahima-look.css'
import App from './App'

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
