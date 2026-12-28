// bloccs_web dashboard JS — bundled by esbuild into priv/static/assets/app.js.
// Self-contained: brings its own Phoenix + LiveView socket so the host app needs
// no JS wiring.
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"


const csrfToken = document
  .querySelector("meta[name='csrf-token']")
  ?.getAttribute("content")

window.addEventListener("phx:bloccs-download", ({detail}) => {
  const a = document.createElement("a")
  a.download = "trace.bloccs-trace"
  a.href = URL.createObjectURL(new Blob([detail.json], {type: "application/json"}))
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 1000)
})

const liveSocket = new LiveSocket(document.querySelector("script[data-live-path]").dataset.livePath, Socket, {
  params: { _csrf_token: csrfToken },
  hooks: {
    GraphViewport: {
      mounted() {
        const svg = this.el.querySelector("svg")
        if (!this.el.querySelector("[data-zoom]")) return
        const initial = svg.getAttribute("viewBox")
        let drag
        const update = (x,y,w,h) => {
          this.box = [x,y,w,h].join(" ")
          svg.setAttribute("viewBox",this.box)
        }
        this.el.addEventListener("click",e => {
          const factor = Number(e.target.dataset.zoom)
          if (!factor) return
          if (factor === 1) {
            this.box = initial
            svg.setAttribute("viewBox",initial)
            return
          }
          const {x,y,width:w,height:h} = svg.viewBox.baseVal
          update(x+w*(1-factor)/2,y+h*(1-factor)/2,w*factor,h*factor)
        })
        svg.addEventListener("pointerdown",e => {
          if (e.target.closest("a")) return
          svg.setPointerCapture(e.pointerId)
          drag = [e.clientX,e.clientY]
        })
        svg.addEventListener("pointermove",e => {
          if (!drag || !svg.hasPointerCapture(e.pointerId)) return
          const {x,y,width:w,height:h} = svg.viewBox.baseVal
          const scale = svg.getScreenCTM().a
          update(x+(drag[0]-e.clientX)/scale,y+(drag[1]-e.clientY)/scale,w,h)
          drag = [e.clientX,e.clientY]
        })
      },
      updated() {
        if (this.box) this.el.querySelector("svg").setAttribute("viewBox",this.box)
      }
    }
  },
})

liveSocket.connect()
window.liveSocket = liveSocket
