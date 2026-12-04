/**
 * Generador en memoria de documentos Microsoft Word OpenXML (.docx) a partir
 * del HTML editable de contratos, pagarés y pignoraciones para envío exclusivo al Área Legal.
 */
public with sharing class FSC_DocumentoLegalWordBuilder {
	private static final String NS_W = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
	private static final String NS_R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

	private class NodoContexto {
		public String etiqueta;
		public String clases;
		public Boolean ignorar;
		public Boolean negrita;
		public String alineacion;

		public NodoContexto(String etiqueta, String clases, Boolean ignorar, Boolean negrita, String alineacion) {
			this.etiqueta = etiqueta;
			this.clases = clases;
			this.ignorar = ignorar;
			this.negrita = negrita;
			this.alineacion = alineacion;
		}
	}

	public static Blob generarDocx(String html, String tituloDocumento) {
		String cuerpoXml = construirCuerpoOpenXml(html);
		String referenciaPie = limpiarXmlTexto(String.isBlank(tituloDocumento) ? 'Documento Legal - Área Legal' : tituloDocumento);

		Compression.ZipWriter zip = new Compression.ZipWriter();
		zip.addEntry('[Content_Types].xml', Blob.valueOf(contentTypesXml()));
		zip.addEntry('_rels/.rels', Blob.valueOf(rootRelsXml()));
		zip.addEntry('word/_rels/document.xml.rels', Blob.valueOf(documentRelsXml()));
		zip.addEntry('word/styles.xml', Blob.valueOf(stylesXml()));
		zip.addEntry('word/footer1.xml', Blob.valueOf(footerXml(referenciaPie)));
		zip.addEntry('word/document.xml', Blob.valueOf(documentXml(cuerpoXml)));
		return zip.getArchive();
	}

	public static String nombreArchivoDocx(String tituloBase) {
		String limpio = String.isBlank(tituloBase) ? 'Documento_Legal' : tituloBase.trim();
		if (limpio.toLowerCase().endsWith('.pdf')) {
			limpio = limpio.substring(0, limpio.length() - 4);
		}
		if (limpio.toLowerCase().endsWith('.docx')) {
			limpio = limpio.substring(0, limpio.length() - 5);
		}
		limpio = limpio.replaceAll('[\\\\/:*?"<>|]+', '_').replaceAll('\\s+', ' ').trim();
		if (String.isBlank(limpio)) {
			limpio = 'Documento_Legal';
		}
		return limpio + '.docx';
	}

	@TestVisible
	private static String construirCuerpoOpenXml(String html) {
		if (String.isBlank(html)) {
			return parrafoXml('', 'left', false, false);
		}

		List<String> elementos = new List<String>();
		List<NodoContexto> pila = new List<NodoContexto>();
		List<String> runsActuales = new List<String>();
		String alineacionParrafo = 'both';
		Boolean esTituloParrafo = false;

		Boolean enBody = !html.toLowerCase().contains('<body');
		Boolean enTabla = false;
		Boolean enCelda = false;
		List<List<String>> filasTabla = new List<List<String>>();
		List<String> filaActual = null;
		List<String> parrafosCelda = null;
		Integer contadorArticulo = 0;

		Matcher tokens = Pattern.compile('(?s)<!--.*?-->|<[^>]+>|[^<]+').matcher(html);
		while (tokens.find()) {
			String token = tokens.group();
			if (token.startsWith('<!--')) {
				continue;
			}

			if (token.startsWith('<')) {
				String tagLimpio = token.trim();
				String lower = tagLimpio.toLowerCase();
				Boolean esCierre = lower.startsWith('</');
				Boolean autoCerrado = tagLimpio.endsWith('/>');
				String nombreTag = extraerNombreTag(lower, esCierre);

				if (nombreTag == 'body') {
					enBody = !esCierre;
					continue;
				}
				if (!enBody) {
					continue;
				}

				if (nombreTag == 'br') {
					if (!estaIgnorado(pila)) {
						runsActuales.add('<w:r>' + propiedadesRun(estaEnNegrita(pila), esTituloParrafo) + '<w:br/></w:r>');
					}
					continue;
				}

				if (nombreTag == 'img' || nombreTag == 'meta' || nombreTag == 'hr' || nombreTag == 'link') {
					continue;
				}

				if (!esCierre) {
					String clases = extraerAtributo(tagLimpio, 'class').toLowerCase();
					Boolean ignorarActual =
						estaIgnorado(pila) ||
						nombreTag == 'script' ||
						nombreTag == 'style' ||
						tieneClase(clases, 'contrato-pie-pagina') ||
						tieneClase(clases, 'sig-marker');
					Boolean negritaActual =
						estaEnNegrita(pila) ||
						nombreTag == 'b' ||
						nombreTag == 'strong' ||
						nombreTag.startsWith('h') ||
						tieneClase(clases, 'strong') ||
						tieneClase(clases, 'title') ||
						tieneClase(clases, 'subtitle') ||
						tieneClase(clases, 'signature-heading');
					String alineacionActual = resolverAlineacion(nombreTag, clases, alineacionHerencia(pila));

					if (!ignorarActual && tieneClase(clases, 'page-break')) {
						cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, enCelda ? parrafosCelda : elementos);
						(enCelda ? parrafosCelda : elementos).add('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
					}

					if (!ignorarActual && (tieneClase(clases, 'signature-line') || tieneClase(clases, 'line'))) {
						cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, enCelda ? parrafosCelda : elementos);
						(enCelda ? parrafosCelda : elementos).add(parrafoXml('______________________________', 'center', false, false));
					}

					if (!ignorarActual && nombreTag == 'span' && tieneClase(clases, 'articulo')) {
						contadorArticulo++;
						runsActuales.add(runTextoXml('ARTÍCULO ' + contadorArticulo + '. ', true, esTituloParrafo));
					}

					if (!ignorarActual && nombreTag == 'table') {
						cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, elementos);
						enTabla = true;
						filasTabla = new List<List<String>>();
					} else if (!ignorarActual && enTabla && nombreTag == 'tr') {
						filaActual = new List<String>();
					} else if (!ignorarActual && enTabla && (nombreTag == 'td' || nombreTag == 'th')) {
						enCelda = true;
						parrafosCelda = new List<String>();
						alineacionParrafo = 'center';
						esTituloParrafo = false;
					} else if (!ignorarActual && esEtiquetaBloque(nombreTag, clases)) {
						cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, enCelda ? parrafosCelda : elementos);
						alineacionParrafo = alineacionActual;
						esTituloParrafo =
							nombreTag == 'h1' ||
							nombreTag == 'h2' ||
							tieneClase(clases, 'title');
					}

					if (!autoCerrado) {
						pila.add(new NodoContexto(nombreTag, clases, ignorarActual, negritaActual, alineacionActual));
					}
				} else {
					NodoContexto cerrado = desapilarHasta(pila, nombreTag);
					Boolean ignoradoAlCerrar = cerrado != null && cerrado.ignorar;

					if (!ignoradoAlCerrar) {
						if (enTabla && (nombreTag == 'td' || nombreTag == 'th')) {
							cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, parrafosCelda);
							if (parrafosCelda.isEmpty()) {
								parrafosCelda.add('<w:p/>');
							}
							if (filaActual != null) {
								filaActual.add(String.join(parrafosCelda, ''));
							}
							enCelda = false;
							parrafosCelda = null;
							alineacionParrafo = alineacionHerencia(pila);
							esTituloParrafo = false;
						} else if (enTabla && nombreTag == 'tr') {
							if (filaActual != null && !filaActual.isEmpty()) {
								filasTabla.add(filaActual);
							}
							filaActual = null;
						} else if (enTabla && nombreTag == 'table') {
							if (!filasTabla.isEmpty()) {
								elementos.add(tablaXml(filasTabla));
							}
							enTabla = false;
							filasTabla = new List<List<String>>();
						} else if (cerrado != null && esEtiquetaBloque(cerrado.etiqueta, cerrado.clases)) {
							cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, enCelda ? parrafosCelda : elementos);
							alineacionParrafo = alineacionHerencia(pila);
							esTituloParrafo = false;
						}
					}
				}
				continue;
			}

			if (!enBody || estaIgnorado(pila)) {
				continue;
			}

			String textoDecodificado = token.unescapeHtml4().replaceAll('\\[\\[!.*?\\]\\]', '');
			String textoNormalizado = textoDecodificado.replaceAll('[\\r\\n\\t]+', ' ').replaceAll(' {2,}', ' ');
			if (String.isBlank(textoNormalizado)) {
				continue;
			}
			if (runsActuales.isEmpty()) {
				textoNormalizado = textoNormalizado.replaceFirst('^\\s+', '');
			}
			runsActuales.add(runTextoXml(textoNormalizado, estaEnNegrita(pila), esTituloParrafo));
		}

		cerrarParrafoPendiente(runsActuales, alineacionParrafo, esTituloParrafo, elementos);
		if (elementos.isEmpty()) {
			elementos.add(parrafoXml('', 'left', false, false));
		}
		return String.join(elementos, '');
	}

	private static void cerrarParrafoPendiente(
		List<String> runsActuales,
		String alineacion,
		Boolean esTitulo,
		List<String> destino
	) {
		if (runsActuales == null || runsActuales.isEmpty() || destino == null) {
			return;
		}
		String estilo = esTitulo ? '<w:pStyle w:val="Heading1"/>' : '';
		String jc = '<w:jc w:val="' + (String.isBlank(alineacion) ? 'both' : alineacion) + '"/>';
		String espaciado = esTitulo
			? '<w:spacing w:before="200" w:after="140" w:line="276" w:lineRule="auto"/><w:keepNext/>'
			: '<w:spacing w:after="80" w:line="276" w:lineRule="auto"/>';
		destino.add('<w:p><w:pPr>' + estilo + jc + espaciado + '</w:pPr>' + String.join(runsActuales, '') + '</w:p>');
		runsActuales.clear();
	}

	private static String parrafoXml(String texto, String alineacion, Boolean negrita, Boolean esTitulo) {
		String jc = '<w:jc w:val="' + (String.isBlank(alineacion) ? 'both' : alineacion) + '"/>';
		String espaciado = '<w:spacing w:after="80" w:line="276" w:lineRule="auto"/>';
		String run = String.isBlank(texto) ? '' : runTextoXml(texto, negrita, esTitulo);
		return '<w:p><w:pPr>' + jc + espaciado + '</w:pPr>' + run + '</w:p>';
	}

	private static String runTextoXml(String texto, Boolean negrita, Boolean esTitulo) {
		String seguro = limpiarXmlTexto(texto);
		return '<w:r>' + propiedadesRun(negrita, esTitulo) + '<w:t xml:space="preserve">' + seguro + '</w:t></w:r>';
	}

	private static String propiedadesRun(Boolean negrita, Boolean esTitulo) {
		String tamano = esTitulo ? '28' : '24';
		String color = esTitulo ? '003366' : '333333';
		String tagNegrita = (negrita || esTitulo) ? '<w:b/><w:bCs/>' : '';
		return '<w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/>' +
			tagNegrita +
			'<w:color w:val="' +
			color +
			'"/><w:sz w:val="' +
			tamano +
			'"/><w:szCs w:val="' +
			tamano +
			'"/></w:rPr>';
	}

	private static String tablaXml(List<List<String>> filas) {
		Integer maxColumnas = 1;
		for (List<String> fila : filas) {
			if (fila.size() > maxColumnas) {
				maxColumnas = fila.size();
			}
		}
		Integer anchoPct = Integer.valueOf(5000 / maxColumnas);
		List<String> filasXml = new List<String>();
		for (List<String> fila : filas) {
			List<String> celdasXml = new List<String>();
			for (String contenidoCelda : fila) {
				celdasXml.add(
					'<w:tc><w:tcPr><w:tcW w:w="' +
						anchoPct +
						'" w:type="pct"/><w:tcMar><w:top w:w="80" w:type="dxa"/><w:bottom w:w="80" w:type="dxa"/><w:left w:w="120" w:type="dxa"/><w:right w:w="120" w:type="dxa"/></w:tcMar></w:tcPr>' +
						contenidoCelda +
						'</w:tc>'
				);
			}
			filasXml.add('<w:tr>' + String.join(celdasXml, '') + '</w:tr>');
		}
		return '<w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/>' +
			'<w:tblBorders>' +
			'<w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'<w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'<w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'<w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'<w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'<w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>' +
			'</w:tblBorders></w:tblPr>' +
			String.join(filasXml, '') +
			'</w:tbl>';
	}

	private static Boolean esEtiquetaBloque(String tag, String clases) {
		if (tag == 'p' || tag == 'li' || tag == 'blockquote' || Pattern.matches('h[1-6]', tag)) {
			return true;
		}
		if (tag == 'div') {
			return !tieneClase(clases, 'doc-copy') &&
				!tieneClase(clases, 'signature-section') &&
				!tieneClase(clases, 'notary-block') &&
				!tieneClase(clases, 'sign-wrap') &&
				!tieneClase(clases, 'sign-grid') &&
				!tieneClase(clases, 'page-break');
		}
		return false;
	}

	private static String resolverAlineacion(String tag, String clases, String heredada) {
		if (
			tag == 'h1' ||
			tag == 'h2' ||
			tieneClase(clases, 'title') ||
			tieneClase(clases, 'center') ||
			tieneClase(clases, 'centered') ||
			tieneClase(clases, 'signature-name') ||
			tieneClase(clases, 'signature-role') ||
			tieneClase(clases, 'signature-box') ||
			tieneClase(clases, 'notary-signature') ||
			tieneClase(clases, 'label')
		) {
			return 'center';
		}
		if (
			tieneClase(clases, 'signature-heading') ||
			tieneClase(clases, 'signature-entity') ||
			tieneClase(clases, 'folio-header') ||
			tieneClase(clases, 'folio-title') ||
			tieneClase(clases, 'reference-code') ||
			tieneClase(clases, 'reference')
		) {
			return 'left';
		}
		if (tag == 'p') {
			return 'both';
		}
		return String.isBlank(heredada) ? 'both' : heredada;
	}

	private static Boolean tieneClase(String clases, String buscada) {
		if (String.isBlank(clases) || String.isBlank(buscada)) {
			return false;
		}
		for (String item : clases.split('\\s+')) {
			if (item == buscada) {
				return true;
			}
		}
		return false;
	}

	private static String extraerNombreTag(String lowerTag, Boolean esCierre) {
		String inicio = esCierre ? lowerTag.substring(2) : lowerTag.substring(1);
		Matcher m = Pattern.compile('^([a-z0-9:_-]+)').matcher(inicio.trim());
		return m.find() ? m.group(1) : '';
	}

	private static String extraerAtributo(String tag, String atributo) {
		Matcher m = Pattern.compile('(?i)\\b' + atributo + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').matcher(tag);
		if (!m.find()) {
			return '';
		}
		return m.group(1) != null ? m.group(1) : (m.group(2) != null ? m.group(2) : '');
	}

	private static Boolean estaIgnorado(List<NodoContexto> pila) {
		return !pila.isEmpty() && pila[pila.size() - 1].ignorar;
	}

	private static Boolean estaEnNegrita(List<NodoContexto> pila) {
		return !pila.isEmpty() && pila[pila.size() - 1].negrita;
	}

	private static String alineacionHerencia(List<NodoContexto> pila) {
		return pila.isEmpty() ? 'both' : pila[pila.size() - 1].alineacion;
	}

	private static NodoContexto desapilarHasta(List<NodoContexto> pila, String nombreTag) {
		for (Integer i = pila.size() - 1; i >= 0; i--) {
			if (pila[i].etiqueta == nombreTag) {
				NodoContexto objetivo = pila[i];
				while (pila.size() > i) {
					pila.remove(pila.size() - 1);
				}
				return objetivo;
			}
		}
		return null;
	}

	private static String limpiarXmlTexto(String entrada) {
		if (entrada == null) {
			return '';
		}
		String sinControl = entrada.replaceAll('[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]', '');
		return sinControl.escapeXml();
	}

	private static String contentTypesXml() {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
			'<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
			'<Default Extension="xml" ContentType="application/xml"/>' +
			'<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' +
			'<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>' +
			'<Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/>' +
			'</Types>';
	}

	private static String rootRelsXml() {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
			'<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
			'</Relationships>';
	}

	private static String documentRelsXml() {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
			'<Relationship Id="rIdStyles" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>' +
			'<Relationship Id="rIdFooter1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/>' +
			'</Relationships>';
	}

	private static String stylesXml() {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<w:styles xmlns:w="' +
			NS_W +
			'">' +
			'<w:docDefaults>' +
			'<w:rPrDefault><w:rPr>' +
			'<w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/>' +
			'<w:color w:val="333333"/>' +
			'<w:sz w:val="24"/><w:szCs w:val="24"/>' +
			'<w:lang w:val="es-DO"/>' +
			'</w:rPr></w:rPrDefault>' +
			'<w:pPrDefault><w:pPr><w:spacing w:after="80" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault>' +
			'</w:docDefaults>' +
			'<w:style w:type="paragraph" w:default="1" w:styleId="Normal">' +
			'<w:name w:val="Normal"/>' +
			'</w:style>' +
			'<w:style w:type="paragraph" w:styleId="Heading1">' +
			'<w:name w:val="heading 1"/>' +
			'<w:basedOn w:val="Normal"/>' +
			'<w:pPr><w:keepNext/><w:spacing w:before="280" w:after="120"/><w:pBdr><w:bottom w:val="single" w:sz="6" w:space="4" w:color="003366"/></w:pBdr></w:pPr>' +
			'<w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:b/><w:bCs/><w:color w:val="003366"/><w:sz w:val="28"/><w:szCs w:val="28"/></w:rPr>' +
			'</w:style>' +
			'</w:styles>';
	}

	private static String footerXml(String referenciaEscapada) {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<w:ftr xmlns:w="' +
			NS_W +
			'">' +
			'<w:p><w:pPr><w:jc w:val="right"/><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr>' +
			'<w:r><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:color w:val="808080"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr>' +
			'<w:t xml:space="preserve">Uso exclusivo Área Legal · ' +
			referenciaEscapada +
			' · Página </w:t></w:r>' +
			'<w:fldSimple w:instr="PAGE"><w:r><w:rPr><w:rFonts w:ascii="Arial" w:hAnsi="Arial" w:cs="Arial"/><w:color w:val="808080"/><w:sz w:val="17"/><w:szCs w:val="17"/></w:rPr><w:t>1</w:t></w:r></w:fldSimple>' +
			'</w:p></w:ftr>';
	}

	private static String documentXml(String cuerpoXml) {
		return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
			'<w:document xmlns:w="' +
			NS_W +
			'" xmlns:r="' +
			NS_R +
			'">' +
			'<w:body>' +
			cuerpoXml +
			'<w:sectPr>' +
			'<w:footerReference w:type="default" r:id="rIdFooter1"/>' +
			'<w:pgSz w:w="12240" w:h="15840"/>' +
			'<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/>' +
			'</w:sectPr>' +
			'</w:body></w:document>';
	}
}
