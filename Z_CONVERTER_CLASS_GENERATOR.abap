*&---------------------------------------------------------------------*
*& Report Z_CONVERTER_CLASS_GENERATOR
*&---------------------------------------------------------------------*
*&
*&---------------------------------------------------------------------*
REPORT Z_CONVERTER_CLASS_GENERATOR.

TYPES: BEGIN OF ty_rulebook,
         file_name          TYPE string,
         message_identifier TYPE /pe1/dte_message_type,
         target_class_name  TYPE /pe1/dte_bpe_classname,
         direction          TYPE /pe1/dte_bpe_direction,
         status             TYPE string,
       END OF ty_rulebook.

DATA: gt_rulebook TYPE STANDARD TABLE OF ty_rulebook,
      go_alv      TYPE REF TO cl_salv_table,
      gx_msg      TYPE REF TO cx_salv_msg.

DATA: go_alv_mapping_grid TYPE REF TO cl_gui_alv_grid.

TYPES: BEGIN OF ty_alv_mapping,
         xsd_path      TYPE string,
         target_object TYPE char3,
         pe_field      TYPE string,
       END OF ty_alv_mapping.

DATA: gt_alv_mapping TYPE STANDARD TABLE OF ty_alv_mapping,
      lo_root        TYPE REF TO /pe1/if_xml_tag_display.

DATA: go_custom_container TYPE REF TO cl_gui_custom_container,
      go_splitter         TYPE REF TO cl_gui_splitter_container,
      go_container_top    TYPE REF TO cl_gui_container,
      go_container_bot    TYPE REF TO cl_gui_container.

DATA: ok_code TYPE sy-ucomm.

CLASS lcl_event_handler DEFINITION.
  PUBLIC SECTION.
    METHODS: on_user_command FOR EVENT added_function OF cl_salv_events
      IMPORTING e_salv_function.
ENDCLASS.

CLASS lcl_event_handler IMPLEMENTATION.
  METHOD on_user_command.
    IF e_salv_function = 'GENERATE'.
      PERFORM generate_end_to_end.
    ENDIF.
  ENDMETHOD.
ENDCLASS.

DATA: go_event_handler TYPE REF TO lcl_event_handler.

SELECTION-SCREEN BEGIN OF BLOCK b1 WITH FRAME TITLE TEXT-001.
  PARAMETERS: p_file  TYPE string LOWER CASE OBLIGATORY,
              p_direc TYPE /pe1/dte_bpe_direction DEFAULT 'IN'.
SELECTION-SCREEN END OF BLOCK b1.

AT SELECTION-SCREEN ON VALUE-REQUEST FOR p_file.

  DATA: lt_files TYPE filetable,
        lv_rc    TYPE i.
  cl_gui_frontend_services=>file_open_dialog(
    CHANGING
      file_table = lt_files
      rc         = lv_rc ).
  IF lv_rc > 0.
    p_file = lt_files[ 1 ]-filename.
  ENDIF.


START-OF-SELECTION.
  PERFORM upload_and_parse.

END-OF-SELECTION.
  PERFORM display_alv.

FORM upload_and_parse.

  DATA: ls_rulebook TYPE ty_rulebook,
        lv_xstring  TYPE xstring,
        lt_xcontent TYPE sdokcntbins,
        lv_filename TYPE string.

  lv_filename = p_file.

  CALL METHOD cl_gui_frontend_services=>gui_upload
    EXPORTING
      filename = lv_filename
      filetype = 'BIN'
    CHANGING
      data_tab = lt_xcontent
    EXCEPTIONS
      OTHERS   = 1.

  IF sy-subrc = 0.
    TRY.

        CALL TRANSFORMATION id
          SOURCE XML lt_xcontent
          RESULT XML lv_xstring.

        DATA(lo_xsd) = /pe1/cl_sepa_xsd=>create_from_stream(
          iv_xsd_stream = lv_xstring
          iv_flg_dialog = abap_true ).

        lo_root ?= lo_xsd->/pe1/if_xml_display~get_root_element( ).
        PERFORM extract_xsd_elements USING lo_root lo_xsd.

        ls_rulebook-file_name          = p_file.
        ls_rulebook-message_identifier = lo_xsd->xsd_name.

        DATA(lv_class_suffix) = |{ ls_rulebook-message_identifier }_{ p_direc }|.
        REPLACE ALL OCCURRENCES OF '.' IN lv_class_suffix WITH ''.
        TRANSLATE lv_class_suffix TO UPPER CASE.
        ls_rulebook-target_class_name  = |ZCL_PE_CONV_{ lv_class_suffix }|.
        ls_rulebook-status             = 'Ready for Generation'.
        ls_rulebook-direction = p_direc.
        APPEND ls_rulebook TO gt_rulebook.

      CATCH cx_root INTO DATA(lx_error).
        MESSAGE 'Error parsing XSD file' TYPE 'S' DISPLAY LIKE 'E'." [3].
    ENDTRY.
  ELSE.
    MESSAGE 'Failed to upload the file' TYPE 'S' DISPLAY LIKE 'E'.
  ENDIF.
ENDFORM.

FORM display_alv.
*  TRY.
*
*      CALL METHOD cl_salv_table=>factory
*        IMPORTING
*          r_salv_table = go_alv
*        CHANGING
*          t_table      = gt_rulebook.
*
*      go_alv->set_screen_status(
*        pfstatus      = 'SALV_STANDARD'
*        report        = sy-repid
*        set_functions = go_alv->c_functions_all ).
*
*      DATA(lo_events) = go_alv->get_event( ).
*      CREATE OBJECT go_event_handler.
*      SET HANDLER go_event_handler->on_user_command FOR lo_events.
*
*      go_alv->get_columns( )->set_optimize( abap_true ).
*      go_alv->display( ).
*
*    CATCH cx_salv_msg INTO gx_msg.
*      MESSAGE gx_msg TYPE 'E'.
*  ENDTRY.

  CALL SCREEN 100.
ENDFORM.

FORM generate_end_to_end.
  DATA: ls_rulebook LIKE LINE OF gt_rulebook,
        lv_new_tr   TYPE trkorr.
  TRY.
      READ TABLE gt_rulebook INTO ls_rulebook INDEX 1.
      CHECK sy-subrc = 0.

      DATA: ls_class          TYPE vseoclass,
            ls_inheritance    TYPE vseoextend,
            lt_implementings  TYPE seor_implementings_r,
            ls_implementing   TYPE vseoimplem,
            lt_redefinitions  TYPE seor_redefinitions_r,
            ls_redefinition   TYPE seoredef,
            lt_method_sources TYPE seo_method_source_table,
            ls_method_source  TYPE seo_method_source,
            lt_source         TYPE seop_source.

      ls_class-clsname   = ls_rulebook-target_class_name.
      ls_class-descript  = 'Auto-generated Rulebook Converter'.
      ls_class-langu     = sy-langu.
      ls_class-state     = '1'. " 1 = Implemented
      ls_class-clsccincl = abap_true.
      ls_class-unicode   = abap_true.
      ls_class-fixpt     = abap_true.

      ls_implementing-clsname = ls_class-clsname.
      IF ls_rulebook-direction = 'IN'.
        ls_implementing-refclsname = '/PE1/IF_BADI_FH_XML_CONV_IPM'.
      ELSE.
        ls_implementing-refclsname = '/PE1/IF_BADI_FH_XML_CONV_OPM'.
      ENDIF.
      ls_implementing-state = '1'.
      APPEND ls_implementing TO lt_implementings.

      CALL FUNCTION 'SEO_CLASS_CREATE_COMPLETE'
        EXPORTING
          devclass                     = '$TMP'
          version                      = '1'
          authority_check              = abap_true
          overwrite                    = abap_true
          suppress_refactoring_support = abap_true
          method_sources               = lt_method_sources
        CHANGING
          class                        = ls_class
          inheritance                  = ls_inheritance
          redefinitions                = lt_redefinitions
          implementings                = lt_implementings
        EXCEPTIONS
          existing                     = 1
          is_interface                 = 2
          db_error                     = 3
          no_access                    = 4
          OTHERS                       = 5.

      IF sy-subrc <> 0.
        MESSAGE 'Error generating class via SEOQ.' TYPE 'E'.
        RETURN.
      ENDIF.

      DATA: enhref          TYPE REF TO if_enh_tool,
            badiimpl_tool   TYPE REF TO cl_enh_tool_badi_impl,
            impldata        TYPE enh_badi_impl_data,
            lv_devclass     TYPE devclass VALUE '$TMP',
            ls_filter_value TYPE enh_badiimpl_filter_value,
            ls_filter_tree  TYPE enh_badiimpl_filter_tree,
            ls_filter_root  TYPE enh_badiimpl_filter_root,
            l_filter        TYPE enh_badiimpl_filter_id.

      CALL METHOD cl_enh_factory=>create_enhancement
        EXPORTING
          enhname     = 'ZEHI_TEST'
          enhtype     = cl_abstract_enh_tool_redef=>credefinition
          enhtooltype = cl_enh_tool_badi_impl=>tooltype
        IMPORTING
          enhancement = enhref
        CHANGING
          devclass    = lv_devclass.

      badiimpl_tool ?= enhref.
      badiimpl_tool->set_spot_name( '/PE1/BADI_FH_XML_CONVERTER' ).

      CLEAR impldata.
      impldata-spot_name  = '/PE1/BADI_FH_XML_CONVERTER'.
      impldata-badi_name  = '/PE1/BADI_FH_XML_CONVERTER_IPM'.
      impldata-impl_name  = 'ZEHI_TEST'.
      impldata-impl_class = ls_class-clsname.
      impldata-active     = 'X'.
      impldata-is_default = ''.

      CLEAR impldata-filter_root.
      CLEAR impldata-filter_tree.
      CLEAR impldata-filter_values.
      CLEAR impldata-filters.

      ls_filter_root-root = 1.

      l_filter-filter_name       = 'MESSAGE_IDENTIFIER'.
      l_filter-id                = 1.
      INSERT l_filter INTO TABLE ls_filter_root-filters.

      INSERT ls_filter_root INTO TABLE impldata-filter_root.

      ls_filter_value-id = 1.
      ls_filter_value-filter_name        = 'MESSAGE_IDENTIFIER'.
      ls_filter_value-filter_type        = 'C'.
      ls_filter_value-compare            = '='.
      ls_filter_value-filter_char_value1 = '/ISO_PAIN.008.001.08'.
      APPEND ls_filter_value TO impldata-filter_values.


      CALL METHOD badiimpl_tool->add_implementation
        EXPORTING
          im_implementation = impldata.

      badiimpl_tool->if_enh_object~save( ).
      badiimpl_tool->if_enh_object~generate( ).

      badiimpl_tool->if_enh_object~unlock( ).

    CATCH "cx_enh_root
          cx_enh_mod_not_allowed
          cx_enh_canceled
          cx_enh_io_error
          cx_enh_permission_denied
          cx_enh_is_locked
          cx_enh_internal_error
          cx_enh_create_error
          cx_enh_is_not_modifiable
      INTO DATA(lx_enh_error).
      DATA(lv_error) = lx_enh_error->get_text( ).
  ENDTRY.

ENDFORM.
*&---------------------------------------------------------------------*
*& Form extract_xsd_elements
*&---------------------------------------------------------------------*
*& text
*&---------------------------------------------------------------------*
*&      --> LO_ROOT
*&      --> LO_XSD
*&---------------------------------------------------------------------*
FORM extract_xsd_elements USING io_item TYPE REF TO /pe1/if_xml_tag_display
                                io_xsd  TYPE REF TO /pe1/cl_sepa_xsd.

  DATA: lt_items TYPE TABLE OF REF TO /pe1/if_xml_tag_display,
        lo_child TYPE REF TO /pe1/if_xml_tag_display,
        ls_alv   TYPE ty_alv_mapping.

  lt_items = io_xsd->/pe1/if_xml_display~get_children( io_item = io_item ).

  LOOP AT lt_items INTO lo_child.

    ls_alv-xsd_path = lo_child->get_path( iv_flg_split_path = abap_false ).
    IF NOT line_exists( gt_alv_mapping[ xsd_path = ls_alv-xsd_path ] ).
      APPEND ls_alv TO gt_alv_mapping.
    ENDIF.


    PERFORM extract_xsd_elements USING lo_child io_xsd.

  ENDLOOP.

ENDFORM.
*&---------------------------------------------------------------------*
*& Module STATUS_0100 OUTPUT
*&---------------------------------------------------------------------*
*&
*&---------------------------------------------------------------------*
MODULE status_0100 OUTPUT.
  SET PF-STATUS 'SALV_STANDARD'.
* SET TITLEBAR 'xxx'.

  IF go_custom_container IS INITIAL.

    CREATE OBJECT go_custom_container
      EXPORTING
        container_name = 'CONTAINER'.

    CREATE OBJECT go_splitter
      EXPORTING
        parent  = go_custom_container
        rows    = 2
        columns = 1.

    CALL METHOD go_splitter->get_container
      EXPORTING
        row       = 1
        column    = 1
      RECEIVING
        container = go_container_top.

    CALL METHOD go_splitter->get_container
      EXPORTING
        row       = 2
        column    = 1
      RECEIVING
        container = go_container_bot.

    TRY.
        CALL METHOD cl_salv_table=>factory
          EXPORTING
            r_container  = go_container_top " Assign to top half
          IMPORTING
            r_salv_table = go_alv
          CHANGING
            t_table      = gt_rulebook.

        go_alv->display( ).
      CATCH cx_salv_msg.
    ENDTRY.

    PERFORM display_mapping_alv.

  ENDIF.
ENDMODULE.

FORM display_mapping_alv.

  DATA: lt_fieldcat TYPE lvc_t_fcat,
        ls_fieldcat TYPE lvc_s_fcat,
        ls_layout   TYPE lvc_s_layo.

  CREATE OBJECT go_alv_mapping_grid
    EXPORTING
      i_parent = go_container_bot.

  CLEAR ls_fieldcat.
  ls_fieldcat-fieldname = 'XSD_PATH'.
  ls_fieldcat-scrtext_l = 'XSD Element Path'.
  APPEND ls_fieldcat TO lt_fieldcat.

  CLEAR ls_fieldcat.
  ls_fieldcat-fieldname = 'TARGET_OBJECT'.
  ls_fieldcat-scrtext_l = 'Target (PO/ORP/RCP)'.
  ls_fieldcat-edit      = abap_true.
  APPEND ls_fieldcat TO lt_fieldcat.

  CLEAR ls_fieldcat.
  ls_fieldcat-fieldname = 'PE_FIELD'.
  ls_fieldcat-scrtext_l = 'Payment Engine Field'.
  ls_fieldcat-edit      = abap_true.
  APPEND ls_fieldcat TO lt_fieldcat.

  ls_layout-cwidth_opt = abap_true.

  CALL METHOD go_alv_mapping_grid->set_table_for_first_display
    EXPORTING
      is_layout       = ls_layout
    CHANGING
      it_outtab       = gt_alv_mapping
      it_fieldcatalog = lt_fieldcat.

ENDFORM.
*&---------------------------------------------------------------------*
*&      Module  USER_COMMAND_0100  INPUT
*&---------------------------------------------------------------------*
*       text
*----------------------------------------------------------------------*
MODULE user_command_0100 INPUT.
*  ok_code = sy-ucomm.

  CASE ok_code.
    WHEN 'BACK' OR 'EXIT' OR 'CANC'.
      cl_gui_cfw=>flush( ).
      LEAVE TO SCREEN 0.
    WHEN 'GENERATE'.
      PERFORM generate_end_to_end.
  ENDCASE.

  CLEAR ok_code.
ENDMODULE.
