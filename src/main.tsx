import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter, Routes, Route } from 'react-router-dom'
import './index.css'
import { Layout } from './components/Layout'
import { LandingPage } from './pages/LandingPage'
import { ProductPage } from './pages/ProductPage'
import { PocPage } from './pages/PocPage'

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <BrowserRouter>
      <Routes>
        <Route element={<Layout />}>
          <Route path="/" element={<LandingPage />} />
          <Route path="/product" element={<ProductPage />} />
          <Route path="/poc" element={<PocPage />} />
        </Route>
      </Routes>
    </BrowserRouter>
  </StrictMode>,
)
