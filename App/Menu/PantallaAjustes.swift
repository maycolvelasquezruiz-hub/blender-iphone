import Photos
import SwiftUI

/// Los ajustes de toda la app: fotos, bajar y música.
struct PantallaAjustes: View {
    @Environment(\.dismiss) private var cerrar
    @AppStorage("verCopiado") private var verCopiado = true
    @AppStorage("albumes") private var albumes = true
    @AppStorage("fondoLiso") private var liso = false
    @AppStorage("formatoMusica") private var formato = FormatoMusica.original.rawValue
    @AppStorage("conSonido") private var conSonido = false
    @State private var tema = Ajustes.tema
    @State private var sesiones: [String]?
    @State private var versiones: Versiones?
    @State private var poniendo = false
    @State private var aviso: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    aspecto
                    fotos
                    bajar
                    musica
                    cuentas
                    motor
                    Section {
                        LabeledContent("Versión", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    } footer: {
                        Text("Baja solo lo que tengas derecho a guardar. Hecha con yt-dlp, gallery-dl, FFmpeg, LAME y Python, que son de código abierto. Los videos de TikTok se piden a TikWM, que solo recibe el enlace.")
                    }
                }
                .listRowBackground(Color.primary.opacity(0.07))
            }
            .scrollContentBackground(.hidden)
            .background { FondoSuave() }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Listo", systemImage: "checkmark") { cerrar() }.accessibilityIdentifier("cerrar") } }
        }
        .task {
            sesiones = Sesiones.abiertas()
            // Preguntar la versión prendería el motor: solo si ya está andando.
            if Motor.uno.andando { versiones = try? await Motor.uno.pedir("versiones", [:], como: Versiones.self) }
        }
    }

    private var aspecto: some View {
        Section {
            Picker("Apariencia", selection: $tema) { ForEach(Ajustes.Tema.allCases, id: \.self) { Text($0.nombre).tag($0) } }
                .pickerStyle(.menu)
                .onChange(of: tema) { _, t in
                    Ajustes.tema = t
                    if let v = Ventana.clave { UIView.transition(with: v, duration: 0.3, options: .transitionCrossDissolve) { v.overrideUserInterfaceStyle = t.estilo } }
                }
            Picker("Fondo de Bajar y Música", selection: $liso) {
                Text("Con color").tag(false)
                Text("Negro o blanco").tag(true)
            }
            .pickerStyle(.menu)
        } header: { Text("Aspecto") }
    }

    private var fotos: some View {
        Section {
            Toggle("Videos con sonido", isOn: $conSonido).tint(.green)   // en blanco no se distingue si está prendido
            Toggle("Un álbum por página", isOn: $albumes).tint(.green)
            Button("Permiso de fotos") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
        } header: { Text("Fotos") } footer: {
            Text(Guardador.estado == .authorized || Guardador.estado == .notDetermined
                 ? "Lo que bajes de TikTok va al álbum TikTok, lo de Facebook al álbum Facebook, y así."
                 : "Para usar álbumes, da acceso total en Ajustes › Galería › Fotos.")
        }
    }

    private var bajar: some View {
        Section {
            Toggle("Abrir lo que copié al entrar a Bajar", isOn: $verCopiado).tint(.green)
            Button("Pegar sin que pregunte") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
        } header: { Text("Bajar") } footer: {
            Text("Para que el iPhone no pregunte cada vez: toca «Pegar sin que pregunte», entra a «Pegar desde otras apps» y elige «Permitir».")
        }
    }

    private var musica: some View {
        Section {
            Picker("Formato al bajar", selection: $formato) { ForEach(FormatoMusica.alBajar) { Text($0.nombre).tag($0.rawValue) } }.pickerStyle(.menu)
        } header: { Text("Música") } footer: {
            Text("Original es la que mejor suena: queda tal como la entrega la página, casi siempre en Opus. En cada canción lo puedes cambiar.")
        }
    }

    private var cuentas: some View {
        Section {
            if let sesiones {
                if sesiones.isEmpty { Text("No has iniciado sesión en ninguna página").foregroundStyle(.secondary) }
                ForEach(sesiones, id: \.self) { d in
                    HStack(spacing: 12) {
                        IconoSitio(nombre: Sitio.deDominio(d)?.nombre ?? d, lado: 30)
                        Text(Sitio.deDominio(d)?.nombre ?? d)
                        Spacer()
                        Button("Cerrar sesión", role: .destructive) {
                            Task { await Sesiones.cerrar(d); self.sesiones = Sesiones.abiertas() }
                        }
                        .font(.subheadline).buttonStyle(.borderless)
                    }
                }
            } else { ProgressView() }
        } header: { Text("Tus cuentas") } footer: {
            Text("Las sesiones se quedan en este iPhone. Solo se usan con su misma página y solo cuando pide cuenta.")
        }
    }

    private var motor: some View {
        Section {
            Button { actualizar() } label: {
                HStack {
                    Text("Poner al día")
                    Spacer()
                    if poniendo { ProgressView() }
                }
            }
            .disabled(poniendo)
            .accessibilityIdentifier("poner-al-dia")
        } header: { Text("Motor de descargas") } footer: {
            Text(aviso ?? "Si una página deja de bajar, toca aquí: trae lo último sin volver a instalar la app." + (versiones.map { "\nyt-dlp \($0.yt_dlp) · gallery-dl \($0.gallery_dl) · Python \($0.python)" } ?? ""))
        }
    }

    private func actualizar() {
        poniendo = true
        Motor.uno.prender()
        Task {
            do {
                let c = try await Motor.uno.pedir("actualizar", ["carpeta": Motor.piezas.path], como: Cambios.self).cambios
                aviso = c.isEmpty ? "Ya tienes lo último." : "Listo: \(c.map { "\($0.pieza) \($0.ahora)" }.joined(separator: ", ")). Cierra Galería y vuelve a abrirla para usarlo."
            } catch { aviso = (error as? Fallo)?.texto ?? error.localizedDescription }
            poniendo = false
        }
    }
}
