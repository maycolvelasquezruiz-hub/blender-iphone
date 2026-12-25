import AVFoundation
import Photos
import PhotosUI
import SwiftUI

/// La miniatura guardada de algo que ya se bajó.
struct Recuerdo: View {
    var hecha: Hecha
    @State private var imagen: UIImage?
    var body: some View {
        Color.hueco
        .overlay {
            if let imagen { Image(uiImage: imagen).resizable().scaledToFill() } else { Image(systemName: hecha.icono).font(.title2).foregroundStyle(.secondary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .overlay(alignment: .topLeading) { IconoSitio(nombre: hecha.sitio, lado: 26).padding(8) }
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: hecha.icono).font(.caption2.bold()).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.5), in: .circle).padding(7)
        }
        .task(id: hecha.id) {
            guard let m = hecha.miniatura else { return }
            imagen = UIImage(contentsOfFile: Gestor.miniaturas.appending(path: m).path)
        }
    }
}

struct FilaTarea: View {
    @Environment(Central.self) private var central
    var tarea: Tarea
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Miniatura(direccion: tarea.hallazgo.miniatura, lado: 240).frame(width: 52, height: 66).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(tarea.hallazgo.titulo.isEmpty ? tarea.hallazgo.sitio : tarea.hallazgo.titulo).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text("\(tarea.hallazgo.sitio) · \(tarea.nombre)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            BarraDescarga(tarea: tarea, suelta: false)
        }
        .padding(14)
        .tarjeta()
    }
}

struct PantallaDescargas: View {
    @Environment(Gestor.self) private var gestor
    @Environment(Central.self) private var central
    @State private var filtro = ""
    @State private var vaciar = false

    private var lista: [Hecha] { filtro.isEmpty ? gestor.hechas : gestor.hechas.filter { $0.sitio == filtro } }
    private var sitios: [String] { Array(Set(gestor.hechas.map(\.sitio))).sorted() }

    var body: some View {
        NavigationStack {
            Group {
                if gestor.hechas.isEmpty && gestor.tareas.isEmpty {
                    Vacio(icono: "arrow.down.circle", titulo: "Aún no bajas nada", texto: "Copia un enlace y abre Bajador: aquí queda todo lo que bajes.")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(gestor.tareas) { FilaTarea(tarea: $0) }
                            if sitios.count > 1 { filtros }
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                                ForEach(lista) { h in celda(h) }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 30)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { FondoSuave() }
            .navigationTitle("Descargas")
            .toolbar {
                if !gestor.hechas.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Más", systemImage: "ellipsis") {
                            Button("Limpiar esta lista", systemImage: "eraser", role: .destructive) { vaciar = true }
                        }
                    }
                }
            }
            .confirmationDialog("Solo se limpia esta lista. Tus fotos, videos y canciones no se borran.", isPresented: $vaciar, titleVisibility: .visible) {
                Button("Limpiar la lista", role: .destructive) { withAnimation { gestor.vaciar() } }
            }
        }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach([""] + sitios, id: \.self) { s in
                    let esta = filtro == s
                    Button { withAnimation(.snappy) { filtro = s } } label: {
                        Text(s.isEmpty ? "Todo" : s).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 38)
                            .foregroundStyle(esta ? Color.sobreAcento : .primary)
                            .glassEffect(esta ? .regular.tint(.acento.opacity(0.9)).interactive() : .regular.interactive(), in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollClipDisabled()
    }

    private func celda(_ h: Hecha) -> some View {
        Button { central.abrir(h) } label: {
            Recuerdo(hecha: h).aspectRatio(0.75, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(h.sitio), \(h.titulo)")
        .accessibilityIdentifier("hecha")
        .contextMenu {
            Button("Ver la publicación", systemImage: "link") { central.ver(h.enlace) }
            Button("Copiar el enlace", systemImage: "doc.on.doc") { central.copiar(h.enlace) }
            Button("Quitar de la lista", systemImage: "eraser", role: .destructive) { withAnimation { gestor.quitar(h) } }
        } preview: {
            VStack(alignment: .leading, spacing: 8) {
                Recuerdo(hecha: h).frame(width: 260, height: 340)
                Text(h.titulo).font(.subheadline.weight(.semibold)).lineLimit(3)
                Text([h.autor, h.medida, Medida.peso(h.peso)].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 260)
            .padding(14)
        }
    }
}

/// Abre lo que quedó guardado en Fotos, a pantalla completa.
struct Visor: View {
    let hecha: Hecha
    @Environment(\.dismiss) private var cerrar
    @State private var cosas: [PHAsset] = []
    @State private var listo = false
    @State private var pagina: Int? = 0
    @State private var fondo: UIImage?

    var body: some View {
        ZStack {
            FondoDe(imagen: fondo)
            if cosas.isEmpty, listo {
                Vacio(icono: "photo.badge.exclamationmark", titulo: "Ya no está en Fotos", texto: "La borraste de tu galería o Bajador no tiene permiso para verla.")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(cosas.enumerated()), id: \.offset) { n, a in
                            CosaDeFotos(cosa: a, activa: (pagina ?? 0) == n) { i in if (pagina ?? 0) == n { fondo = Imagenes.borrosa(i) } }
                                .containerRelativeFrame([.horizontal, .vertical])
                                .id(n)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $pagina)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) { arriba }
        .preferredColorScheme(.dark)
        .task {
            cosas = Guardador.cosas(hecha.ids)
            listo = true
        }
    }

    private var arriba: some View {
        HStack {
            Button("Cerrar", systemImage: "xmark") { cerrar() }.accessibilityIdentifier("cerrar")
                .frame(width: 46, height: 46).glassEffect(.regular.interactive(), in: .circle)
            Spacer()
            Text(cosas.count > 1 ? "\(hecha.sitio) · \((pagina ?? 0) + 1) de \(cosas.count)" : hecha.sitio).font(.subheadline.weight(.semibold)).monospacedDigit()
                .padding(.horizontal, 18).frame(height: 46).glassEffect(.regular, in: .capsule)
            Spacer()
            Menu {
                Button("Abrir en Fotos", systemImage: "photo.on.rectangle") { if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) } }
                Button("Ver la publicación", systemImage: "link") { Central.uno.ver(hecha.enlace) }
            } label: { Image(systemName: "ellipsis").frame(width: 46, height: 46).contentShape(.circle) }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Más")
        }
        .labelStyle(.iconOnly).font(.body.weight(.semibold)).buttonStyle(.plain).foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.top, 6)
    }
}

/// Una foto, un video o una Live Photo de la galería.
struct CosaDeFotos: View {
    let cosa: PHAsset
    let activa: Bool
    var alLlegar: (UIImage) -> Void
    @State private var imagen: UIImage?
    @State private var viva: PHLivePhoto?
    @State private var p = Pantallita()
    @State private var hayVideo = false

    private var esViva: Bool { cosa.mediaSubtypes.contains(.photoLive) }

    var body: some View {
        ZStack {
            if let imagen { Image(uiImage: imagen).resizable().scaledToFit() }
            if let viva { VistaViva(foto: viva, activa: activa).aspectRatio(viva.size.width / max(1, viva.size.height), contentMode: .fit) }
            if hayVideo { LienzoVideo(aparato: p.aparato) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { if hayVideo { p.alternar() } }
        .overlay { if hayVideo, p.estado == .listo, !p.andando { BotonGrande() } }
        .overlay(alignment: .bottom) {
            if hayVideo { BarraVideo(p: p).padding(.horizontal, 24).padding(.bottom, 46) }
            else if esViva { InsigniaViva().padding(.bottom, 50) }
        }
        .accessibilityIdentifier(esViva ? "cosa-viva" : cosa.mediaType == .video ? "cosa-video" : "cosa-foto")
        .onChange(of: activa) { _, si in
            if hayVideo { si ? p.seguir() : p.pausar() }
            if si, let imagen { alLlegar(imagen) }
        }
        .onDisappear { p.cerrar(); hayVideo = false }
        .task { await traer() }
    }

    private func traer() async {
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        let medida = CGSize(width: 1500, height: 2800)
        PHImageManager.default().requestImage(for: cosa, targetSize: medida, contentMode: .aspectFit, options: o) { i, _ in
            guard let i else { return }
            imagen = i
            if activa { alLlegar(i) }
        }
        if esViva {
            let v = PHLivePhotoRequestOptions()
            v.deliveryMode = .highQualityFormat
            v.isNetworkAccessAllowed = true
            PHImageManager.default().requestLivePhoto(for: cosa, targetSize: medida, contentMode: .aspectFit, options: v) { l, _ in if let l { viva = l } }
        } else if cosa.mediaType == .video {
            PHImageManager.default().requestPlayerItem(forVideo: cosa, options: nil) { i, _ in
                guard let i else { return }
                Task { @MainActor in
                    p.cargar(archivo: i, andar: activa)
                    hayVideo = true
                }
            }
        }
    }
}

/// La Live Photo de verdad: se mueve al llegar y al mantenerla presionada.
private struct VistaViva: UIViewRepresentable {
    var foto: PHLivePhoto
    var activa: Bool
    final class Memoria { var movida = false }
    func makeCoordinator() -> Memoria { Memoria() }
    func makeUIView(context: Context) -> PHLivePhotoView {
        let v = PHLivePhotoView()
        v.contentMode = .scaleAspectFit
        return v
    }
    func updateUIView(_ v: PHLivePhotoView, context: Context) {
        if v.livePhoto !== foto { v.livePhoto = foto }
        if activa, !context.coordinator.movida {
            context.coordinator.movida = true
            v.startPlayback(with: .full)
        } else if !activa {
            context.coordinator.movida = false
        }
    }
}
