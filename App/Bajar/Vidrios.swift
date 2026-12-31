import SwiftUI

extension Color {
    /// Lo que resalta: blanco de noche, negro de día.
    static let acento = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .white : .black })
    /// Lo que se escribe encima del acento.
    static let sobreAcento = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
    static let fondo = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? .black : UIColor(white: 0.96, alpha: 1) })
    /// El botón Pegar lo dibuja el iPhone con letras blancas: de noche necesita un gris para leerse.
    static let pegar = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.36, alpha: 1) : .black })
    static let hueco = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(white: 0.89, alpha: 1) })
}

/// Las páginas que salen en el inicio. El ícono lo entrega la propia página, como en un navegador.
struct Sitio: Identifiable, Hashable {
    var nombre: String
    var dominio: String
    var portada: String
    var entrar: String
    var color: Color
    var id: String { nombre }

    static let todos: [Sitio] = [
        .init(nombre: "TikTok", dominio: "tiktok.com", portada: "https://www.tiktok.com/", entrar: "https://www.tiktok.com/login", color: .black),
        .init(nombre: "Facebook", dominio: "facebook.com", portada: "https://m.facebook.com/", entrar: "https://m.facebook.com/login/", color: Color(red: 0.09, green: 0.47, blue: 0.95)),
        .init(nombre: "Instagram", dominio: "instagram.com", portada: "https://www.instagram.com/", entrar: "https://www.instagram.com/accounts/login/", color: Color(red: 0.84, green: 0.2, blue: 0.5)),
        .init(nombre: "YouTube", dominio: "youtube.com", portada: "https://m.youtube.com/", entrar: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https://m.youtube.com/", color: Color(red: 0.92, green: 0.1, blue: 0.1)),
        .init(nombre: "X", dominio: "x.com", portada: "https://x.com/", entrar: "https://x.com/i/flow/login", color: .black),
        .init(nombre: "Pinterest", dominio: "pinterest.com", portada: "https://www.pinterest.com/", entrar: "https://www.pinterest.com/login/", color: Color(red: 0.74, green: 0.03, blue: 0.11)),
        .init(nombre: "SoundCloud", dominio: "soundcloud.com", portada: "https://m.soundcloud.com/", entrar: "https://m.soundcloud.com/signin", color: Color(red: 0.95, green: 0.35, blue: 0.05)),
        .init(nombre: "Threads", dominio: "threads.com", portada: "https://www.threads.com/", entrar: "https://www.threads.com/login", color: .black),
    ]

    static func de(_ nombre: String) -> Sitio? { todos.first { $0.nombre == nombre } }
    static func deDominio(_ d: String) -> Sitio? { todos.first { $0.dominio == d } }
}

/// Ícono redondo de una página; mientras llega (o si no llega), su inicial.
struct IconoSitio: View {
    var nombre: String
    var lado: CGFloat = 52
    @State private var imagen: UIImage?

    var body: some View {
        let sitio = Sitio.de(nombre)
        ZStack {
            if let imagen {
                RoundedRectangle(cornerRadius: lado * 0.28, style: .continuous).fill(.white)
                Image(uiImage: imagen).resizable().interpolation(.high).scaledToFit()
                    .frame(width: lado * 0.66, height: lado * 0.66)
                    .clipShape(RoundedRectangle(cornerRadius: lado * 0.12, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: lado * 0.28, style: .continuous).fill(sitio?.color ?? .gray)
                Text(String(nombre.prefix(1))).font(.system(size: lado * 0.46, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
        }
        .frame(width: lado, height: lado)
        .overlay(RoundedRectangle(cornerRadius: lado * 0.28, style: .continuous).strokeBorder(.primary.opacity(0.08)))
        .task(id: nombre) {
            guard let d = sitio?.dominio else { return }
            imagen = await Imagenes.uno.traer("https://www.google.com/s2/favicons?sz=128&domain_url=https://www.\(d)", lado: 128)
        }
        .accessibilityLabel(nombre)
    }
}

enum Medida {
    static func peso(_ b: Int) -> String {
        if b <= 0 { return "" }
        let mb = Double(b) / 1_000_000
        if mb >= 1000 { return String(format: "%.1f GB", mb / 1000) }
        if mb >= 100 { return String(format: "%.0f MB", mb) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return "\(max(1, b / 1000)) KB"
    }
    static func tiempo(_ s: Double) -> String {
        guard s >= 0.5, s.isFinite else { return "" }
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
    static func vistas(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1f M de vistas", Double(n) / 1_000_000) }
        if n >= 1000 { return "\(n / 1000) mil vistas" }
        return n > 0 ? "\(n) vistas" : ""
    }
}

extension View {
    /// Una tarjeta de vidrio.
    func tarjeta(_ radio: CGFloat = 24) -> some View { glassEffect(.regular, in: .rect(cornerRadius: radio, style: .continuous)) }
    /// Un botón chico que va encima de una tarjeta: vidrio sobre vidrio se vería sucio.
    func encima<S: Shape>(_ forma: S) -> some View { background(.primary.opacity(0.12), in: forma) }
    /// Toque suave en los dedos.
    func toque(_ cuando: some Equatable) -> some View { sensoryFeedback(.selection, trigger: cuando) }
}

/// El botón principal: blanco de noche y negro de día, con el brillo del vidrio.
struct BotonPrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var vale
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.headline)
            .foregroundStyle(Color.sobreAcento)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(Color.acento.opacity(vale ? 1 : 0.4), in: .capsule)
            .glassEffect(.clear.interactive(), in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25), value: c.isPressed)
    }
}

/// El título grande a la izquierda, igual que en las pantallas de fotos.
struct TituloIzquierda: ToolbarContent {
    var texto: String
    init(_ t: String) { texto = t }
    var body: some ToolbarContent {
        ToolbarItem(placement: .title) { Text(verbatim: "") }
        ToolbarItem(placement: .topBarLeading) {
            Text(texto).font(.system(size: 27, weight: .bold)).fixedSize().padding(.leading, 4).accessibilityAddTraits(.isHeader)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

struct Vacio: View {
    var icono: String
    var titulo: String
    var texto: String
    var body: some View {
        ContentUnavailableView { Label(titulo, systemImage: icono) } description: { Text(texto) }
    }
}
