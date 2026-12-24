import SwiftUI

struct Ajustes: View {
    @Environment(\.dismiss) private var cerrar
    @AppStorage("verCopiado") private var verCopiado = true
    @AppStorage("albumes") private var albumes = true
    @AppStorage("fondoLiso") private var liso = false
    @State private var sesiones: [String]?
    @State private var versiones: Versiones?
    @State private var poniendo = false
    @State private var aviso: String?

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        Toggle("Abrir lo que copié", isOn: $verCopiado).tint(.green)   // en blanco no se distingue si está prendido
                        Button("Pegar sin que pregunte") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    } header: { Text("Enlaces") } footer: {
                        Text("Para que el iPhone no pregunte cada vez: toca «Pegar sin que pregunte», entra a «Pegar desde otras apps» y elige «Permitir».")
                    }
                    Section {
                        Toggle("Un álbum por página", isOn: $albumes).tint(.green)
                    } header: { Text("Galería") } footer: {
                        Text(Guardador.estado == .authorized || Guardador.estado == .notDetermined
                             ? "Lo de TikTok va al álbum TikTok, lo de Facebook al álbum Facebook, y así."
                             : "Para usar álbumes, da acceso completo en Ajustes › Bajador › Fotos.")
                    }
                    Section {
                        Picker("Fondo", selection: $liso) {
                            Text("Con color").tag(false)
                            Text("Negro o blanco").tag(true)
                        }
                        .pickerStyle(.menu)
                    } header: { Text("Aspecto") } footer: {
                        Text("Sin color, el fondo es negro de noche y blanco de día. Al mirar un video o una foto siempre toma sus colores.")
                    }
                    Section {
                        if let sesiones {
                            if sesiones.isEmpty { Text("No has iniciado sesión en ninguna página").foregroundStyle(.secondary) }
                            ForEach(sesiones, id: \.self) { d in
                                HStack(spacing: 12) {
                                    IconoSitio(nombre: Sitio.deDominio(d)?.nombre ?? d, lado: 30)
                                    Text(Sitio.deDominio(d)?.nombre ?? d)
                                    Spacer()
                                    Button("Cerrar sesión", role: .destructive) {
                                        Task { await Sesiones.cerrar(d); self.sesiones = await Sesiones.abiertas() }
                                    }
                                    .font(.subheadline).buttonStyle(.borderless)
                                }
                            }
                        } else { ProgressView() }
                    } header: { Text("Tus cuentas") } footer: {
                        Text("Las sesiones se quedan en este iPhone. Solo se usan con su misma página y solo cuando pide cuenta.")
                    }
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
                    Section {
                        LabeledContent("Versión", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    } footer: {
                        Text("Baja solo lo que tengas derecho a guardar. Hecha con yt-dlp, gallery-dl, FFmpeg y Python, que son de código abierto. Los videos de TikTok se piden a TikWM, que solo recibe el enlace.")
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
            sesiones = await Sesiones.abiertas()
            versiones = try? await Motor.uno.pedir("versiones", [:], como: Versiones.self)
        }
    }

    private func actualizar() {
        poniendo = true
        Task {
            do {
                let c = try await Motor.uno.pedir("actualizar", ["carpeta": Motor.piezas.path], como: Cambios.self).cambios
                aviso = c.isEmpty ? "Ya tienes lo último." : "Listo: \(c.map { "\($0.pieza) \($0.ahora)" }.joined(separator: ", ")). Cierra Bajador y vuelve a abrirlo para usarlo."
            } catch { aviso = (error as? Fallo)?.texto ?? error.localizedDescription }
            poniendo = false
        }
    }
}
