import { Link, Outlet, useLocation } from 'react-router-dom'
import './Layout.css'

export function Layout() {
  const location = useLocation()

  return (
    <>
      <nav className="nav">
        <div className="nav-inner container">
          <Link to="/" className="nav-logo">
            <span className="nav-logo-icon">C</span>
            <span className="nav-logo-text">Cam Caddie</span>
          </Link>
          <div className="nav-links">
            <Link to="/" className={`nav-link ${location.pathname === '/' ? 'active' : ''}`}>
              Home
            </Link>
            <Link to="/product" className={`nav-link ${location.pathname === '/product' ? 'active' : ''}`}>
              Product
            </Link>
            <Link to="/poc" className={`nav-link ${location.pathname === '/poc' ? 'active' : ''}`}>
              Technical POC
            </Link>
          </div>
        </div>
      </nav>
      <main>
        <Outlet />
      </main>
    </>
  )
}
